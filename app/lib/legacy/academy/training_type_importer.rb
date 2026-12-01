module Legacy
  module Academy
    # Phase 6b.2a — `academy/training_type` → `TrainingType` (référentiel hub-scopé,
    # PAS un recordable). Comme TrainingLocationImporter : hérite directement de
    # Legacy::Importer, injecte le hub par les attributs, idempotent (LegacyRef) +
    # fusion par nom dans le hub.
    #
    # Colonnes legacy consommées :
    #   academy_training_types.name        → TrainingType.name
    #   academy_training_types.description → description
    #   academy_training_types.color       → color (palette figée, mêmes valeurs)
    # HORS PÉRIMÈTRE (couche non livrée) : default_categories,
    # default_packs, trainer_ids.
    class TrainingTypeImporter < Legacy::Importer
      def initialize(hub:, creator:)
        @hub = hub
        @creator = creator
        super()
      end

      def legacy_table = "academy_training_types"
      def target_class = TrainingType

      private

      attr_reader :hub, :creator

      def attributes(row)
        { hub: hub, name: row[:name].presence, description: row[:description].presence,
          color: row[:color].presence }.compact
      end

      def match_existing(row)
        return nil if row[:name].blank?
        hub.training_types.where("LOWER(name) = ?", row[:name].to_s.downcase).first
      end
    end
  end
end
