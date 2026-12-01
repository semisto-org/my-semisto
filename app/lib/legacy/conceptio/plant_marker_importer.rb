module Legacy
  module Conceptio
    # Phase 7b — `design/plant_marker` → `PlantMarker` (recordable).
    #
    # Un marqueur = un recordable rattaché au Plan du projet (parent = racine de
    # l'outil, bucket = projet), exactement comme PlantMarkersController.
    #
    # Colonnes legacy consommées :
    #   x / y            → PlantMarker.x / y (fractions 0-1, mêmes unités)
    #   number           → PlantMarker.number (unique par plan côté legacy)
    #   species_name     → PlantMarker.species_name + titre du Recording
    #   diameter_cm      → PlantMarker.diameter_cm
    #   palette_item_id  → PlantMarker.palette_item_id = id du NOUVEAU PaletteItem
    #                      via LegacyRef (FK optionnelle : non résolu → marqueur créé
    #                      sans lien, loggé, réparé au rejeu par enrich)
    #   planting_plan_id → Plan du projet (via LegacyRef, FK requise)
    class PlantMarkerImporter < BaseImporter
      def legacy_table = "design_plant_markers"
      def target_class = PlantMarker

      private

      # Seul le lien palette_item est réparable au rejeu (les coordonnées vivent
      # leur vie dans la prod vivante).
      def attributes(row)
        { palette_item_id: resolve_palette_item(row)&.id }.compact
      end

      def build_record(attrs, row)
        plan = resolve!(row, fk_column: "planting_plan_id", legacy_table: "design_planting_plans", legacy_id: row[:planting_plan_id])
        return nil unless plan

        recording = plan.recording
        Recording.compose!(
          bucket: recording.bucket, creator: creator, parent: recording,
          recordable: PlantMarker.new(
            x: row[:x], y: row[:y], number: row[:number].presence,
            species_name: row[:species_name], diameter_cm: row[:diameter_cm].presence,
            palette_item_id: attrs[:palette_item_id],
            **timestamp_attributes(row)
          ),
          title: row[:species_name]
        ).recordable
      end

      # Absent → nil (aucun log) ; pas encore importé → nil + LegacyUnresolvedRef.
      def resolve_palette_item(row)
        resolve!(row, fk_column: "palette_item_id", legacy_table: "design_project_palette_items", legacy_id: row[:palette_item_id])
      end
    end
  end
end
