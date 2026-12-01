module Legacy
  module Conceptio
    # Phase 7b — `design/project_palette` → `Palette` (racine de l'outil palette).
    #
    # Dans Terranova, la Palette EST la racine de l'outil `palette` du projet —
    # installée par ProjectImporter à la création du bucket. La palette legacy
    # (une par projet, index unique) ne compose donc PAS un second recordable :
    # on LIE sa LegacyRef à la racine existante (sinon doublon d'outil).
    #
    # Colonnes legacy consommées : project_id (chaînage). created_at/updated_at
    # legacy NON portés : la racine a été créée par install_tool! au moment de
    # l'import du projet (dérivables du snapshot via LegacyRef si besoin).
    class PaletteImporter < BaseImporter
      def legacy_table = "design_project_palettes"
      def target_class = Palette

      private

      def attributes(_row) = {}

      # Retourne la racine DÉJÀ persistée de l'outil palette (la base ne re-sauve
      # pas, lie la LegacyRef). Projet non résolu → nil (différé, loggé). Outil
      # absent (projet créé hors import) → installé ici, même chemin que le modèle.
      def build_record(_attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        root = tool_root(project, "palette") ||
               project.install_tool!(kind: "palette", creator: creator).root_recording
        root.recordable
      end
    end
  end
end
