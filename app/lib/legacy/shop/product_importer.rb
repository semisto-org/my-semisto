require "bigdecimal"

module Legacy
  module Shop
    # 8.3b (M.4) — `shop_products` → `Shop::Product` (hub-scopé). Prix legacy TTC
    # (`unit_price`, décimal euros) → `price_cents`. `archived_at` → `active` (inversé).
    # Taux TVA legacy validé contre la config du hub (repli 6 % si hors config).
    # Idempotent via LegacyRef (patron Legacy::Importer).
    class ProductImporter < Legacy::Importer
      VAT_FALLBACK = "6"

      def initialize(hub:)
        @hub = hub
        super()
      end

      def legacy_table = "shop_products"
      def target_class = ::Shop::Product

      private

      attr_reader :hub

      def attributes(row)
        {
          name: row[:name].presence || "Produit ##{row[:id]}",
          sku: row[:sku].presence,
          description: row[:description].presence,
          price_cents: cents(row[:unit_price]),
          vat_rate: vat_rate(row[:vat_rate]),
          stock_quantity: row[:stock_quantity].to_i,
          stock_kind: ::Shop::Product::STOCK_KINDS.include?(row[:stock_kind].to_s) ? row[:stock_kind] : "owned",
          active: row[:archived_at].blank?
        }.compact
      end

      def create_only_attributes(_row) = { hub: hub }

      def cents(value) = value.blank? ? 0 : (BigDecimal(value.to_s) * 100).round

      def vat_rate(value)
        rate = value.to_s.strip
        hub.vat_rate_options.include?(rate) ? rate : VAT_FALLBACK
      end
    end
  end
end
