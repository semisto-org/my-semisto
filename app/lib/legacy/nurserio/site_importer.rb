module Legacy
  module Nurserio
    # P.1 — `nursery_nurseries` → Nursery::Site (hub-scopé). Racine du domaine : les
    # lots et les commandes s'y rattachent par LegacyRef.
    class SiteImporter < BaseImporter
      NURSERY_TYPES = %w[semisto partner].freeze
      INTEGRATIONS  = %w[platform manual].freeze

      def legacy_table = "nursery_nurseries"
      def target_class = Nursery::Site

      private

      def attributes(row)
        {
          name: row[:name].presence || "Pépinière legacy ##{row[:id]}",
          nursery_type: NURSERY_TYPES.include?(row[:nursery_type].to_s) ? row[:nursery_type] : "semisto",
          integration: INTEGRATIONS.include?(row[:integration].to_s) ? row[:integration] : "platform",
          is_pickup_point: row[:is_pickup_point].nil? ? true : !!row[:is_pickup_point],
          address: row[:address].to_s, city: row[:city].to_s,
          postal_code: (row[:postal_code] || row[:zip]).to_s, country: row[:country].to_s,
          contact_email: row[:contact_email].to_s, contact_name: row[:contact_name].to_s,
          contact_phone: row[:contact_phone].to_s,
          latitude: row[:latitude], longitude: row[:longitude],
          specialties: Array(row[:specialties])
        }
      end

      def create_only_attributes(_row) = { hub: hub }
    end
  end
end
