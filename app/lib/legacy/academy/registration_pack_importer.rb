module Legacy
  module Academy
    # Phase 6b.2 — `academy/registration_pack` → `RegistrationPack` : la sélection d'un
    # pack PAR un participant à son inscription (many-to-many participant↔pack). Cible
    # NON recordable (comme les référentiels) : on hérite directement de
    # Legacy::Importer (écriture `.save!`), mais on override `build_record` pour résoudre
    # les DEUX FK legacy (participant + pack) via LegacyRef — non résolue → différé.
    #
    # Colonnes legacy consommées :
    #   academy_registration_packs.registration_id → Participant (via LegacyRef)
    #   academy_registration_packs.pack_id         → TrainingPack (via LegacyRef)
    #   academy_registration_packs.quantity        → quantity
    #   academy_registration_packs.unit_price      → price_cents figé (× 100)
    # (subtotal legacy = unit_price × quantity : recalculé par `subtotal_cents`.)
    #
    # Idempotent (LegacyRef) ; FK non résolue loggée (ISC-227) + réparée au rejeu.
    class RegistrationPackImporter < Legacy::Importer
      def initialize(hub:, creator:)
        @hub = hub
        @creator = creator
        super()
      end

      def legacy_table = "academy_registration_packs"
      def target_class = RegistrationPack

      private

      attr_reader :hub, :creator

      def attributes(row)
        { quantity: (row[:quantity] || 1), price_cents: unit_price_cents(row) }.compact
      end

      def build_record(attrs, row)
        pack = resolve!(row, fk_column: "pack_id", legacy_table: "academy_training_packs", legacy_id: row[:pack_id])
        return nil unless pack

        participant = resolve!(row, fk_column: "registration_id", legacy_table: "academy_training_registrations", legacy_id: row[:registration_id])
        return nil unless participant

        RegistrationPack.new(attrs.merge(training_pack: pack, participant: participant))
      end

      # Prix unitaire figé (cents) ; absent → nil (le modèle retombe sur le prix du pack).
      def unit_price_cents(row)
        return nil if row[:unit_price].blank?
        (row[:unit_price].to_f * 100).round
      end
    end
  end
end
