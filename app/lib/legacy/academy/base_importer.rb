module Legacy
  module Academy
    # Phase 6b.4 — base commune des sous-importeurs Academy dont la cible est
    # CONSTRUITE via la spine : soit un recordable composé par `Recording.compose!`,
    # soit une ligne de jointure (Attendance) — donc PAS par le
    # `target_class.new(attributes).save!` par défaut de Legacy::Importer, qui
    # court-circuiterait la spine.
    #
    # On hérite de Legacy::Importer pour réutiliser TOUS ses invariants :
    #   • idempotence — find-by-LegacyRef d'abord, rejeu = zéro doublon ;
    #   • enrich — au rejeu, ne remplit QUE les champs vides (la prod vivante fait foi) ;
    #   • resolve! / unresolved! — FK cross-domaine via LegacyRef ; FK non résolue →
    #     LegacyUnresolvedRef (jamais perdue) + réparée au rejeu (healing) ;
    #   • Report — créés / enrichis / inchangés / non résolus par table.
    #
    # On n'override QUE le hook de création `#build_record` (fourni par la base) :
    # il compose via la spine au lieu de `target_class.new`. Retour `nil` = FK
    # requise pas encore résolue (déjà loggée) → création différée par la base, ni
    # cible ni LegacyRef écrits, reconstruite au rejeu (le propre de l'étrangleur).
    class BaseImporter < Legacy::Importer
      def initialize(hub:, creator:)
        @hub = hub
        @creator = creator
        super()
      end

      private

      attr_reader :hub, :creator

      # Construit ET persiste la cible via la spine, retourne l'enregistrement
      # (ou nil si une FK requise n'est pas encore résolue). Les attributs fusionnés
      # par la base sont ignorés : le recordable est composé depuis la ligne legacy
      # (`row`). — sous-classe
      def build_record(_attrs, _row) = raise NotImplementedError, "#{self.class} doit déclarer build_record"

      # training legacy → Project (bucket) via LegacyRef ; non résolu → nil (différé).
      def resolve_project(row, training_id)
        resolve!(row, fk_column: "training_id", legacy_table: "academy_trainings", legacy_id: training_id)
      end

      # Recording racine d'un outil du projet (participant_list / schedule) —
      # installés par TrainingImporter à la création du projet-bucket.
      def tool_root(project, kind)
        project.tools.find_by(kind: kind)&.root_recording
      end
    end
  end
end
