module Legacy
  module Academy
    # Phase 6b.2a — `academy/training_location` → `TrainingLocation` (référentiel
    # hub-scopé, PAS un recordable). Aucune spine : on hérite directement de
    # Legacy::Importer (écriture via `target_class.new.save!`), et on injecte le hub
    # cible par les attributs. Idempotent (LegacyRef) + fusion par nom dans le hub.
    #
    # Colonnes legacy consommées :
    #   academy_training_locations.name        → TrainingLocation.name
    #   academy_training_locations.address     → address
    #   academy_training_locations.description → description (notes)
    # HORS PÉRIMÈTRE (couche non livrée) : capacity, country, latitude, longitude,
    # location_type, has_accommodation, compatible_training_type_ids.
    class TrainingLocationImporter < Legacy::Importer
      def initialize(hub:, creator:)
        @hub = hub
        @creator = creator
        super()
      end

      def legacy_table = "academy_training_locations"
      def target_class = TrainingLocation

      private

      attr_reader :hub, :creator

      def attributes(row)
        { hub: hub, name: row[:name].presence, address: row[:address].presence,
          description: row[:description].presence }.compact
      end

      # Fusion par nom dans le hub (le référentiel vivant fait foi) : rejeu, ou lieu
      # déjà saisi à la main → pas de doublon.
      def match_existing(row)
        return nil if row[:name].blank?
        hub.training_locations.where("LOWER(name) = ?", row[:name].to_s.downcase).first
      end
    end
  end
end
