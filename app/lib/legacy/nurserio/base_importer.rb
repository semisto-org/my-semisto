module Legacy
  module Nurserio
    # P.1 — base commune des sous-importeurs Nurserio. Les cibles (Nursery::Site/
    # Container/StockBatch/Order/OrderLine) sont des référentiels hub-scopés, PAS des
    # recordables : la branche par défaut de Legacy::Importer (`target_class.new(attrs)
    # .save!`) suffit — aucune composition spine.
    #
    # Hérite de Legacy::Importer pour TOUS ses invariants : idempotence (find-by-
    # LegacyRef d'abord), enrich (ne remplit que les champs vides), resolve!/unresolved!
    # (FK cross-domaine via LegacyRef, jamais perdues), skip-and-log, timestamps legacy
    # posés à la création. Cette base ajoute les résolutions propres à Nurserio :
    # site/contenant (domaines Nurserio via LegacyRef) et botanique Planto (par LegacyRef
    # « plant_species/varieties » si l'espèce a été importée, sinon par NOM LATIN).
    class BaseImporter < Legacy::Importer
      def initialize(hub:)
        @hub = hub
        super()
      end

      private

      attr_reader :hub

      # Montant legacy (euros, numeric/string) → cents EXACTS via BigDecimal.
      def cents(value)
        return nil if value.blank?
        (BigDecimal(value.to_s) * 100).round
      end

      # Site Nurserio via LegacyRef « nursery_nurseries ». Requis côté lot/commande →
      # non résolu = unresolved! (loggé, réparé au rejeu une fois les sites importés).
      def resolve_site(row, fk_column, legacy_id)
        return nil if legacy_id.blank?
        resolve!(row, fk_column: fk_column.to_s, legacy_table: "nursery_nurseries", legacy_id: legacy_id)
      end

      # Contenant Nurserio via LegacyRef « nursery_containers ». Optionnel : absent →
      # nil sans log.
      def resolve_container(row, legacy_id)
        return nil if legacy_id.blank?
        resolve!(row, fk_column: "container_id", legacy_table: "nursery_containers", legacy_id: legacy_id)
      end

      # Espèce Planto : LegacyRef « plant_species » si l'espèce legacy a été importée,
      # sinon correspondance par NOM LATIN (case-insensitive). Non résolue → consignée
      # (unresolved! si un id legacy existe → healing au rejeu ; sinon warn) et compte
      # `@species_unresolved`. Espèce REQUISE → un lot non résolu est différé (build_record).
      def resolve_species(row)
        if row[:species_id].present? && (ref = LegacyRef.for("plant_species", row[:species_id]))
          return ref.new_record
        end
        if (name = row[:species_name].presence) && (found = species_by_latin(::Plant::Species, name))
          return found
        end
        @species_unresolved = @species_unresolved.to_i + 1
        if row[:species_id].present?
          unresolved!(row, fk_column: "species_id", target_table: "plant_species", target_legacy_id: row[:species_id])
        else
          Rails.logger.warn("[Legacy::Nurserio] espèce non résolue par nom latin : #{row[:species_name].inspect} (lot ##{row[:id]})")
        end
        nil
      end

      # Variété Planto (OPTIONNELLE) : LegacyRef « plant_varieties » sinon nom latin.
      # Absente/non trouvée → nil (le lot reste valide sans variété).
      def resolve_variety(row)
        if row[:variety_id].present? && (ref = LegacyRef.for("plant_varieties", row[:variety_id]))
          return ref.new_record
        end
        return species_by_latin(::Plant::Variety, row[:variety_name]) if row[:variety_name].present?
        nil
      end

      def species_by_latin(klass, name)
        klass.where("LOWER(latin_name) = ?", name.to_s.strip.downcase).first
      end
    end
  end
end
