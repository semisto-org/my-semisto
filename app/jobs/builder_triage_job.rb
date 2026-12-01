# ISC-1167→1169 (#1185) — LE TRI D'UNE DEMANDE, PAR NOVA, EN COULISSE.
#
# Ce job prépare le terrain des bâtisseurs quand une demande arrive : doublons
# signalés, étiquettes posées, type discuté en note interne. Tout ce qu'il
# produit vit DANS LES COULISSES de la demande (étiquettes, notes internes) —
# rien dans le fil.
#
# ── NOVA NE PARLE PAS ICI SANS QU'ON L'APPELLE ──────────────────────────────
# Jusqu'au 2026-10-11, ce job postait aussi un commentaire sous chaque demande :
# un merci, une reformulation et, parfois, une question de clarification.
# Michael, ce jour-là : « Ça n'est pas nécessaire, elle ne doit pas intervenir à
# cet endroit sauf si elle est sollicitée. » Le commentaire est donc retiré, et
# avec lui l'abonnement de Nova au fil (c'est le commentaire qui l'abonnait, et
# l'abonnement qui la faisait répondre aux suites, #753). Pour lui parler sur
# une demande, on la cite (`@nova`) — cf. `Recording#summon_nova`.
#
# ── CE QUE NOVA NE FAIT PAS ICI ─────────────────────────────────────────────
# Elle ne fusionne rien (ISC-1168), ne crée aucune étiquette et ne change aucun
# type (ISC-1169), ne change aucun statut. Tout ce qui est irréversible ou
# structurant reste un geste humain ; elle signale, elle propose, elle note.
class BuilderTriageJob < ApplicationJob
  queue_as :default

  # Le mot de la personne n'a pas besoin de plus pour être trié.
  EXTRAIT_DU_CORPS = 2_000
  # Le nombre de demandes proches soumises au jugement du modèle. Dix suffisent :
  # la ressemblance est triée par voix puis par fraîcheur, et personne ne compare
  # sérieusement une demande à sa quinzième voisine.
  CANDIDATS = 10

  def perform(builder_request_id)
    demande = BuilderRequest.find_by(id: builder_request_id) or return
    # IDEMPOTENT (ISC-1172) : `triaged_at` est le seul registre. Un second
    # passage — rejeu de la file, double enfilage — ne refait rien.
    return if demande.triaged_at.present?

    recording = demande.recording or return
    auteur = recording.creator
    return if auteur.nil? || auteur.ai?

    hub = recording.bucket&.hub or return
    Current.hub = hub
    trier(demande, recording, auteur, hub)
  ensure
    Current.hub = nil
  end

  private

  def trier(demande, recording, auteur, hub)
    candidats = BuilderRequest.similar_to(demande, limit: CANDIDATS).to_a
    outils = NovaTools.new(hub: hub, project: recording.bucket, actor: User.nova,
                           builder_request: demande, duplicate_candidates: candidats)

    reponse = NovaBrain.respond(
      prompt: NovaTriagePrompt.new(demande: demande, recording: recording, auteur: auteur,
                                   candidats: candidats).to_s,
      context: "", hub: hub, project: recording.bucket, actor: User.nova,
      tools: outils, triggered_by: auteur)
    # Nova n'est pas configurée (pas de clé) : la demande n'est pas marquée
    # triée — le jour où la clé arrive, elle le sera.
    return if reponse.blank? || reponse == NovaBrain::PLACEHOLDER

    # Ce que le modèle a écrit n'est PAS posté : seuls comptent les gestes de
    # ses outils, déjà inscrits dans les coulisses de la demande.
    demande.update!(triaged_at: Time.current)
  end
end
