# Issue #709 — la pyramide de tuiles pour les fonds de plan déjà en base.
# `ConceptBackground#prepare!` n'enfile le job que sur les NOUVEAUX attachements :
# les orthos déjà déposées (dont les deux de 15 ha qui ont motivé l'issue) n'ont
# rien qui les rattrape. Idempotent : un fond déjà tuilé, ou dont le job est déjà
# en file, n'est pas ré-enfilé.
#
# #1325 — la passe itère les FONDS et non plus les scènes : une scène en porte
# désormais plusieurs, chacun sa pyramide.
#
#   bin/rails concepts:backfill_pyramids
#   bin/rails concepts:backfill_pyramids FORCE=1   # ré-enfile même les prêts
namespace :concepts do
  desc "Enfile la génération de pyramide de tuiles pour tous les fonds de plan éligibles"
  task backfill_pyramids: :environment do
    force = ENV["FORCE"].present?
    enqueued = 0
    skipped = 0

    ConceptBackground.find_each do |background|
      next unless background.tiling_worthwhile?

      # Déjà fait, ou déjà en route : on ne rejoue pas. Une pyramide se compte
      # en minutes de CPU et en autant de fois le poids de l'ortho sur disque —
      # une tâche qui ré-enfile à chaque exécution serait une bombe.
      if !force && (background.tiled? || (background.tiles_pending? && !background.tiles_stalled?))
        skipped += 1
        next
      end

      background.update!(tiles: background.tiles.merge(
        "state" => "pending", "source_blob_id" => background.image.blob.id,
        "enqueued_at" => Time.current.iso8601
      ))
      BackgroundPyramidJob.perform_later(background.id)
      enqueued += 1
      puts "[concepts:backfill_pyramids] ConceptBackground##{background.id} enfilé " \
           "(#{background.image.blob.metadata['width']}×#{background.image.blob.metadata['height']})"
    end

    puts "[concepts:backfill_pyramids] #{enqueued} enfilé(s), #{skipped} déjà à jour."

    # Le rappel qui évite d'attendre pour rien : rien ne garantit qu'un worker
    # tourne (D8 — `SOLID_QUEUE_IN_PUMA` n'est posé nulle part dans le dépôt).
    if enqueued.positive?
      puts "[concepts:backfill_pyramids] Vérifie qu'un worker consomme la file, " \
           "sinon les jobs resteront en attente (voir SOLID_QUEUE_IN_PUMA)."
    end
  end
end
