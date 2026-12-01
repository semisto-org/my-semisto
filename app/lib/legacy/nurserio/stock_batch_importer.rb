module Legacy
  module Nurserio
    # P.1 — `nursery_stock_batches` → Nursery::StockBatch (hub-scopé via le site).
    # Résout : site (LegacyRef nursery_nurseries, requis), espèce Planto (LegacyRef
    # plant_species OU nom latin, requise), variété Planto (optionnelle), contenant
    # (optionnel). Espèce/site non résolus → lot DIFFÉRÉ (build_record → nil, réparé au
    # rejeu une fois Planto/les sites importés). Quantités disponible/réservée reprises
    # VERBATIM (le legacy porte déjà l'état de réservation — pas de re-réservation).
    class StockBatchImporter < BaseImporter
      GROWTH_STAGES = Nursery::StockBatch::GROWTH_STAGES
      STATUSES      = Nursery::StockBatch::STATUSES

      attr_reader :species_unresolved

      def initialize(hub:)
        @species_unresolved = 0
        super
      end

      def legacy_table = "nursery_stock_batches"
      def target_class = Nursery::StockBatch

      private

      def attributes(row)
        {
          site: resolve_site(row, "nursery_id", row[:nursery_id]),
          species: resolve_species(row),
          variety: resolve_variety(row),
          container: resolve_container(row, row[:container_id]),
          quantity: row[:quantity].to_i,
          available_quantity: row[:available_quantity].to_i,
          reserved_quantity: row[:reserved_quantity].to_i,
          growth_stage: GROWTH_STAGES.include?(row[:growth_stage].to_s) ? row[:growth_stage] : "young",
          status: STATUSES.include?(row[:status].to_s) ? row[:status] : "available",
          expected_availability_on: row[:expected_availability_on],
          availability_label: row[:availability_label].to_s,
          price_cents: cents(row[:price] || row[:price_euros]),
          accepts_semos: !!row[:accepts_semos],
          price_semos: row[:price_semos].presence&.to_i,
          origin: row[:origin].to_s,
          sowing_date: row[:sowing_date],
          notes: row[:notes].to_s
        }
      end

      # FK REQUISES (site + espèce) : non résolues → création différée (déjà loggée par
      # resolve!/resolve_species), reconstruite au rejeu — le propre de l'étrangleur.
      def build_record(attrs, _row)
        return nil if attrs[:site].nil? || attrs[:species].nil?
        target_class.new(attrs)
      end
    end
  end
end
