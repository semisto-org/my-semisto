# T7 Réunions (ISC-816/825, #997) — LE job de transcription : l'audio déposé
# devient un transcript, puis les voix connues arrivent pré-attribuées.
#
# ── Queue dédiée, CONCURRENCE 1 ─────────────────────────────────────────────
# Le spike a mesuré 910 Mio de RAM et 293 % de CPU pour UNE transcription. Deux
# réunions en parallèle, c'est la prod de Michael à genoux. La queue est donc
# `transcription` et la concurrence est verrouillée à 1 — pas par convention de
# déploiement (qui se perd), mais dans le job lui-même : la clé est CONSTANTE,
# donc toutes les réunions de tous les hubs font la queue derrière la même
# serrure. `on_conflict: :block` : un second dépôt attend, il ne se jette pas.
#
# ── L'absence de la chaîne n'est pas une panne ───────────────────────────────
# Les binaires ne sont pas dans l'image (décision d'architecture T7). Quand ils
# manquent, le job ne lève RIEN : il pose l'état `unavailable`, nomme ce qui
# manque, et s'arrête. L'audio reste attaché, le dépôt JSON reste ouvert (D8),
# et relancer suffira le jour où le volume sera monté.
class TranscriptionJob < ApplicationJob
  queue_as :transcription

  limits_concurrency key: ->(*) { "meeting-transcription" }, to: 1, duration: 12.hours

  discard_on ActiveJob::DeserializationError
  discard_on ActiveRecord::RecordNotFound

  def perform(transcript_id)
    transcript = MeetingTranscript.find(transcript_id)
    return unless transcript.audio.attached?

    manquants = Transcription::Chain.missing
    return transcript.mark_unavailable!(detail: manquants.join(", ")) if manquants.any?

    Transcription::Pipeline.new(transcript).call
    pre_attribuer(transcript)
  rescue Transcription::Pipeline::Failure => e
    # Un échec NOMMÉ : l'écran le traduit en une phrase et propose de relancer.
    transcript&.mark_failed!(e.code, e.message)
  rescue StandardError => e
    # Le filet : même une panne qu'on n'a pas prévue laisse un état lisible
    # plutôt qu'un transcript bloqué en « en cours » pour l'éternité.
    Rails.logger.error("[TranscriptionJob] #{e.class}: #{e.message}")
    transcript&.mark_failed!(:pipeline_error, "#{e.class}: #{e.message}")
    raise
  end

  private

  # ISC-825/D16 — les voix connues arrivent PRÉ-ATTRIBUÉES, bornées aux
  # candidats de CETTE réunion (les présents réels) et aux empreintes DU HUB.
  # La confirmation humaine reste le geste final : rien n'est confirmé ici.
  def pre_attribuer(transcript)
    candidats = transcript.candidates.pluck(:id)
    return if candidats.empty?

    transcript.speakers.each { |voix| voix.pre_attribuer!(among: candidats) }
  end
end
