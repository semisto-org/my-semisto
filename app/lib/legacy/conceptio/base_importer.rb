module Legacy
  module Conceptio
    # Phase 7b — base commune des sous-importeurs Design (Conceptio), calquée sur
    # Legacy::Academy::BaseImporter : la cible est construite via la spine
    # (`Recording.compose!`) ou via un modèle non-recordable lié au projet — pas
    # par le `target_class.new(attributes).save!` par défaut de Legacy::Importer.
    #
    # On hérite de Legacy::Importer pour réutiliser TOUS ses invariants :
    #   • idempotence — find-by-LegacyRef d'abord, rejeu = zéro doublon ;
    #   • enrich — au rejeu, ne remplit QUE les champs vides (la prod vivante fait foi) ;
    #   • resolve! / unresolved! — FK cross-domaine via LegacyRef ; FK non résolue →
    #     LegacyUnresolvedRef (jamais perdue) + réparée au rejeu (healing) ;
    #   • Report — créés / enrichis / inchangés / non résolus / skippés par table.
    class BaseImporter < Legacy::Importer
      def initialize(hub:, creator:)
        @hub = hub
        @creator = creator
        super()
      end

      private

      attr_reader :hub, :creator

      # design_project legacy → Project (bucket) via LegacyRef ; non résolu → nil (différé).
      def resolve_project(row, project_id)
        resolve!(row, fk_column: "project_id", legacy_table: "design_projects", legacy_id: project_id)
      end

      # Recording racine d'un outil du projet (palette / plan / vault / schedule) —
      # installés par ProjectImporter à la création du projet-bucket.
      def tool_root(project, kind)
        project.tools.find_by(kind: kind)&.root_recording
      end
    end
  end
end
