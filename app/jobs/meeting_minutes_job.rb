# T8 Réunions (ISC-815/831/832, #997) — « Rédige le compte rendu ».
#
# Le job rassemble la matière (MeetingMaterial), applique le gabarit du hub ou
# du type (NovaSkill, D4/ISC-835), demande à Nova, écrit le résultat dans
# `minutes` SIGNÉ NOVA, range les engagements oubliés en suggestions, puis
# diffuse : la carte apparaît en direct sur la page et les participants —
# absents compris — reçoivent une notification de la spine (ISC-832).
#
# ── POURQUOI UN JOB ─────────────────────────────────────────────────────────
# Un appel de modèle dure des dizaines de secondes. La garde (organisateur,
# réunion terminée, CR humain protégé) est passée AVANT, au modèle
# (`ScheduleEntry#request_minutes!`) : ici on ne redemande pas qui a le droit,
# on fait le travail. `perform_later` sans `Current.user` : l'écriture est celle
# de Nova, pas celle d'une session.
#
# REJOUABLE : re-rédiger remplace le compte rendu précédent de Nova et RETIRE
# les suggestions encore en attente (elles portaient sur une lecture périmée).
# Ce qui a été accepté ou écarté ne bouge pas — c'est du travail humain.
class MeetingMinutesJob < ApplicationJob
  queue_as :default
  # Une rédaction à la fois PAR RÉUNION : des demandes répétées ne lancent pas
  # dix appels de modèle en parallèle sur la même matière. La durée couvre un
  # appel lent ; au-delà, la serrure se libère d'elle-même.
  # Nova n'a rien rendu d'utilisable (réponse vide, échec, clé absente) : le
  # compte rendu en place n'est PAS remplacé, et l'échec remonte (Sentry, file
  # des jobs en échec) au lieu de s'écrire « … » sur la page.
  NoMinutes = Class.new(StandardError)

  # Le budget de la rédaction. Une réunion de trois heures, c'est ~60 000 tokens
  # de transcription : le modèle PENSE avant d'écrire, et les 8 192 tokens de la
  # conversation partaient entièrement en pensée (16/12/2026, réunion 10537 :
  # 8 192 tokens rendus, zéro de texte, « … » publié comme compte rendu). On
  # prend le plafond de la rédaction, un effort moyen pour borner la pensée, et
  # le délai de lecture qui va avec.
  MAX_TOKENS = NovaBrain::MAX_TOKENS_CEILING
  EFFORT = "medium"

  limits_concurrency to: 1, key: ->(entry_id, *) { "entry-#{entry_id}" }, duration: 15.minutes

  # Une rédaction est-elle déjà EN FILE (ou en cours) pour cette réunion ? Une
  # requête indexée sur la base de file, par la clé de serrure même que Solid
  # Queue calcule. Un job en échec ne compte pas : on peut redemander.
  def self.pending_for?(entry)
    SolidQueue::Job.where(class_name: name, concurrency_key: new(entry.id, nil).concurrency_key, finished_at: nil)
                   .where.not(id: SolidQueue::FailedExecution.select(:job_id)).exists?
  rescue ActiveRecord::ActiveRecordError
    false
  end

  # Le magasin du `rate_limit` de la demande : le cache de l'app (Solid Cache
  # en production), qu'un test remplace par une mémoire (null_store en test).
  module Cadence
    class << self
      attr_accessor :backend

      def increment(...) = (backend || Rails.cache).increment(...)
    end
  end

  def perform(entry_id, requester_id)
    entry = ScheduleEntry.find_by(id: entry_id) or return
    # ISC-1262 (#1255) — un compte rendu ne se rédige que sur une RÉUNION. La
    # garde est déjà passée à la demande (`request_minutes!`), mais le mode a pu
    # être désactivé entre l'enfilage et l'exécution : on sort sans bruit, comme
    # pour une réunion qui n'est plus terminée.
    return unless entry.meeting_mode?
    return unless entry.meeting_ended?

    recording = entry.recording or return
    hub = recording.bucket&.hub or return
    requester = User.find_by(id: requester_id)

    Current.hub = hub
    template = NovaSkill.minutes_template_for(hub, entry.meeting_type)
    material = MeetingMaterial.new(entry)
    # L'inventaire est pris AVANT l'appel : c'est la matière telle que Nova la lit.
    sources = material.sources

    reply = NovaBrain.respond(
      prompt: MeetingMinutes.prompt(material, template&.corps),
      context: "", hub: hub, project: recording.bucket,
      actor: User.nova, triggered_by: requester,
      max_tokens: MAX_TOKENS, effort: EFFORT, read_timeout: NovaBrain::DRAFTING_READ_TIMEOUT
    )

    body = MeetingMinutes.parse_minutes(reply)
    if NovaBrain.non_answer?(reply) || NovaBrain.non_answer?(body)
      raise NoMinutes, "réunion #{entry.id} : Nova n'a rendu aucun compte rendu (#{reply.to_s.truncate(80)})"
    end

    entry.write_nova_minutes!(MeetingMinutes.to_html(body), template_title: template&.title,
                                                              sources: sources)
    # ISC-1091 (#1173) — LE RÉSUMÉ NARRATIF, écrit dans la foulée : c'est le même
    # appel qui l'a produit, et c'est ici qu'il doit atterrir pour que re-rédiger
    # le compte rendu le régénère tout seul (ce job est déjà rejouable).
    entry.write_recap_summary!(MeetingMinutes.parse_summary(reply))
    file_suggestions(entry, MeetingMinutes.parse_omissions(reply))

    # ISC-832 — le CR est prêt : il apparaît chez ceux qui regardent la page, et
    # ceux qui n'y sont pas l'apprennent par Hey!.
    entry.broadcast_minutes!
    MeetingActionSuggestion.broadcast(entry)
    entry.notify_minutes!(actor: User.nova)
    recording.record_event!(actor: User.nova, action: "minutes_written")
  ensure
    Current.hub = nil
  end

  private

  # Les suggestions encore EN ATTENTE d'une rédaction précédente sont jetées :
  # elles décrivaient une lecture que celle-ci vient de remplacer. Celles qu'on
  # a acceptées ou écartées survivent — on ne repropose pas ce qu'un humain a
  # déjà tranché, et on ne réécrit pas sa décision.
  def file_suggestions(entry, oversights)
    entry.meeting_action_suggestions.pending.destroy_all
    already = entry.meeting_actions.pluck(:body).map { |b| b.to_s.squish.downcase }
    oversights.each do |oversight|
      next if already.include?(oversight[:body].squish.downcase)

      entry.meeting_action_suggestions.create!(body: oversight[:body], quote: oversight[:quote])
    end
  end
end
