module Legacy
  module Nurserio
    # P.1 — `nursery_containers` → Nursery::Container (hub-scopé).
    class ContainerImporter < BaseImporter
      def legacy_table = "nursery_containers"
      def target_class = Nursery::Container

      private

      def attributes(row)
        {
          name: row[:name].presence || "Contenant legacy ##{row[:id]}",
          short_name: (row[:short_name] || row[:label]).to_s,
          volume_liters: row[:volume_liters],
          description: row[:description].to_s,
          sort_order: row[:sort_order].to_i
        }
      end

      def create_only_attributes(_row) = { hub: hub }
    end
  end
end
