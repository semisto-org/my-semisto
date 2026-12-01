module Legacy
  # Phase 7 (ISC-226/227) — importe le catalogue botanique de l'ancienne app
  # (`~/code/terranova`, tables `plant_*`) vers Terranova-2026, en étrangleur
  # idempotent. Orchestre les sous-importeurs (Legacy::Plant::*) dans l'ORDRE DE
  # DÉPENDANCE — le chaînage FK passe EXCLUSIVEMENT par LegacyRef, jamais par clé
  # legacy :
  #
  #   1. contributors → Plant::Contributor      ← attribution des annexes
  #   2. genera       → Plant::Genus            ← racine de la hiérarchie
  #   3. species      → Plant::Species          ← besoin du genre (FK optionnelle, différée si absente)
  #   4. varieties    → Plant::Variety          ← besoin de l'espèce
  #   5. common_names / references / photos / notes → annexes polymorphes
  #      (besoin de leur `target` : genus | species | variety)
  #
  # Ne touche PAS `AcademyImporter` (orchestrateur distinct). Le catalogue est
  # GLOBAL (aucun hub) : contrairement à Academy, aucun `hub` / `creator` requis.
  # La partie « palette / constructeur » du legacy N'EST PAS reprise.
  #
  # FORME DES LIGNES (pré-jointes, extraction hors périmètre — synthétique en test) :
  # chaque collection est un tableau de Hash mimant une ligne legacy (clé `:id` =
  # PK legacy ; annexes : `:target_type` ∈ {genus,species,variety} + `:target_id`).
  #
  #   Legacy::PlantImporter.new.run(
  #     contributors:, genera:, species:, varieties:,
  #     common_names:, references:, photos:, notes:
  #   )
  class PlantImporter
    attr_reader :contributor_importer, :genus_importer, :species_importer, :variety_importer,
                :common_name_importer, :reference_importer, :photo_importer, :note_importer

    def run(contributors: [], genera: [], species: [], varieties: [],
            common_names: [], references: [], photos: [], notes: [])
      @contributor_importer = Plant::ContributorImporter.new.tap { |i| i.run(contributors) }
      @genus_importer       = Plant::GenusImporter.new.tap { |i| i.run(genera) }
      @species_importer     = Plant::SpeciesImporter.new.tap { |i| i.run(species) }
      @variety_importer     = Plant::VarietyImporter.new.tap { |i| i.run(varieties) }
      @common_name_importer = Plant::CommonNameImporter.new.tap { |i| i.run(common_names) }
      @reference_importer   = Plant::ReferenceImporter.new.tap { |i| i.run(references) }
      @photo_importer       = Plant::PhotoImporter.new.tap { |i| i.run(photos) }
      @note_importer        = Plant::NoteImporter.new.tap { |i| i.run(notes) }

      Rails.logger.info("[Legacy::PlantImporter] #{summary}")
      summary
    end

    def summary
      {
        contributors: contributor_importer&.report&.to_h,
        genera:       genus_importer&.report&.to_h,
        species:      species_importer&.report&.to_h,
        varieties:    variety_importer&.report&.to_h,
        common_names: common_name_importer&.report&.to_h,
        references:   reference_importer&.report&.to_h,
        photos:       photo_importer&.report&.to_h,
        notes:        note_importer&.report&.to_h
      }
    end
  end
end
