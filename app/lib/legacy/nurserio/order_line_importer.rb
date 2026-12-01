module Legacy
  module Nurserio
    # P.1 — `nursery_order_lines` → Nursery::OrderLine (hub-scopé via la commande).
    # Résout la commande (LegacyRef nursery_orders) et le lot (LegacyRef
    # nursery_stock_batches) ; le site de la ligne = celui du lot. Snapshots
    # dénormalisés (site/espèce/variété/contenant) PRÉSERVÉS s'ils existent côté legacy,
    # sinon refigés depuis le lot par le modèle. Commande ou lot non résolus → ligne
    # DIFFÉRÉE (build_record → nil), reconstruite au rejeu.
    class OrderLineImporter < BaseImporter
      def legacy_table = "nursery_order_lines"
      def target_class = Nursery::OrderLine

      private

      def attributes(row)
        order = resolve!(row, fk_column: "order_id", legacy_table: "nursery_orders", legacy_id: row[:order_id])
        batch = resolve!(row, fk_column: "stock_batch_id", legacy_table: "nursery_stock_batches", legacy_id: row[:stock_batch_id])
        {
          order: order,
          stock_batch: batch,
          site: batch&.site,
          site_name: row[:site_name].to_s,
          species_name: row[:species_name].to_s,
          variety_name: row[:variety_name].to_s,
          container_name: row[:container_name].to_s,
          quantity: (row[:quantity].presence || 1).to_i,
          reserved_quantity: row[:reserved_quantity].to_i,
          unit_price_cents: cents(row[:unit_price] || row[:unit_price_euros]).to_i,
          unit_price_semos: row[:unit_price_semos].to_i,
          pay_in_semos: !!row[:pay_in_semos]
        }
      end

      def build_record(attrs, _row)
        return nil if attrs[:order].nil? || attrs[:stock_batch].nil?
        target_class.new(attrs)
      end
    end
  end
end
