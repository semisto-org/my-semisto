# ── #1327 (ISC-1398) — TOUTES LES PHOTOS D'UN COUP, MAIS BORNÉ ─────────────
#
# Un album de chantier réel compte 297 médias. « Détecte tout » sur un bouton
# sans borne, c'est 297 appels de modèle déclenchés par un clic, sans que
# personne ait vu le chiffre — et Michael veut pouvoir répondre à « ça va
# exploser le carbone ? » avec un nombre, pas avec un haussement d'épaules.
#
# D'où trois gardes, et chacune répond à une façon précise de perdre de l'argent :
#
#   • LA BORNE (50 par lancement). Le bouton DIT « 50 sur 212 — relancer pour
#     la suite » : on choisit de repartir, on ne le subit pas.
#   • L'IDEMPOTENCE par clé Immich. Une photo qui a déjà une détection est
#     sautée — rejouer le lot ne repaye pas ce qui est déjà payé. C'est la même
#     leçon que `perform_now` après `comment!` : un job qui n'est pas idempotent
#     finit par doubler.
#   • LE SÉQUENTIEL. Cinquante appels en parallèle heurteraient la limite de
#     débit d'Anthropic, et les réessais de `NovaBrain` transformeraient le
#     dépassement en dépense supplémentaire.
#
# UN ÉCHEC N'ARRÊTE PAS LE LOT. Une photo illisible (aperçu absent, modèle en
# panne) est NOTÉE comme telle dans sa détection (`"error"`), puis on passe à la
# suivante. Interrompre les quarante-neuf autres pour une seule serait le pire
# des deux mondes : on aurait payé et on n'aurait rien.
class PlantDetectionBatchJob < ApplicationJob
  queue_as :default

  LIMIT = 50

  def perform(concept_recording_id:, actor_id: nil)
    recording = Recording.find_by(id: concept_recording_id)
    return if recording.nil? || recording.recordable_type != "Concept"

    scene = recording.recordable
    actor = User.find_by(id: actor_id)
    traiter(scene, actor)
  ensure
    scene&.finish_detections_batch!
  end

  private

  def traiter(scene, actor)
    a_faire = a_analyser(scene)
    scene.advance_detections_batch!(done: 0, total: a_faire.size)

    a_faire.each_with_index do |media, rang|
      analyser(scene, media, actor)
      scene.advance_detections_batch!(done: rang + 1, total: a_faire.size)
    end
  end

  def analyser(scene, media, actor)
    PlantDetection.run(media: media, concept: scene, actor: actor)
  rescue StandardError => e
    Rails.logger.warn("[PlantDetectionBatch] #{media.id} : #{e.class} #{e.message}")
    # La trace de l'échec est ÉCRITE, à la place de la liste de plantes : sans
    # elle, la photo repasserait dans le prochain lot et repaierait le même
    # échec, et l'écran ne pourrait pas dire pourquoi elle n'a rien donné.
    scene.remember_detection!(asset_id: media.id, payload: {
      "at" => Time.current.iso8601, "by" => actor&.id, "model" => nil,
      "error" => e.class.name.demodulize, "plants" => []
    })
  end

  # Les IMAGES de l'album qui n'ont pas encore de détection — vidéos exclues
  # (hors périmètre), et bornées.
  def a_analyser(scene)
    client = ImmichClient.new
    return [] unless client.configured? && scene.album_id.present?

    medias, = client.album_media(scene.album_id)
    medias.select { |m| m.kind != "VIDEO" && scene.album_detection_for(m.id).blank? }.first(LIMIT)
  rescue ImmichClient::Error => e
    Rails.logger.warn("[PlantDetectionBatch] album illisible : #{e.message}")
    []
  end
end
