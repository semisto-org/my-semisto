require "bigdecimal"

module Legacy
  module Shop
    # 8.3b (M.4) — `shop_sales` (+ `shop_sale_items`) → `Shop::Sale` (+ lignes). La
    # vente est créée VIA LE MODÈLE : sa finalisation génère la/les recette(s) et le
    # mouvement de caisse (bookkeeping existant) — c'est le SEUL enregistrement de ces
    # ventes côté finances.
    #
    # VERDICT DOUBLE-COMPTAGE (audité sur le snapshot réel) : les 64 ventes legacy ont
    # TOUTES `revenue_id = NULL`, et il n'existe AUCUNE `revenues.revenue_type =
    # 'shop_sale'` → l'import Administratio (`legacy:administratio`) n'a donc importé
    # AUCUNE recette de vente comptoir. Recréer les recettes ici ne double compte RIEN.
    # Garde-fou : si une vente porte un `revenue_id` (legacy comptabilisait la recette
    # séparément), on NE régénère PAS — on LIE la recette déjà importée à la vente.
    #
    # Stock : le stock importé (`shop_products.stock_quantity`) reflète DÉJÀ les ventes
    # passées → on ne le re-décrémente pas (skip_stock_decrement).
    # Idempotent via LegacyRef (la vente existante n'est jamais recréée → pas de recette
    # en double au rejeu).
    class SaleImporter < Legacy::Importer
      PAYMENT_METHODS = {
        "cash"     => "cash",
        "transfer" => "bank_transfer",
        "card"     => "bank_card",
        "stripe"   => "bank_card"
      }.freeze

      def initialize(hub:)
        @hub = hub
        super()
      end

      def legacy_table = "shop_sales"
      def target_class = ::Shop::Sale

      private

      attr_reader :hub

      def attributes(row)
        {
          sold_at: row[:sold_at],
          payment_method: PAYMENT_METHODS.fetch(row[:payment_method].to_s.downcase.strip, "other"),
          customer_label: row[:customer_label].presence,
          note: row[:notes].presence
        }.compact
      end

      def create_only_attributes(_row) = { hub: hub }

      # Construit la vente + ses lignes (produits résolus via LegacyRef) ; la base la
      # persiste (`save!`) → finalisation (recette(s) + caisse). Stock non re-décrémenté.
      def build_record(attrs, row)
        sale = ::Shop::Sale.new(attrs)
        sale.skip_stock_decrement = true
        sale.skip_revenue_generation = row[:revenue_id].present?
        Array(row[:items]).each do |item|
          product = LegacyRef.for("shop_products", item[:shop_product_id])&.new_record
          sale.items.build(
            product: product,
            product_name: product&.name || "Produit ##{item[:shop_product_id]}",
            quantity: item[:quantity].to_i,
            unit_price_cents: cents(item[:unit_price]),
            vat_rate: item[:vat_rate].to_s
          )
        end
        sale
      end

      # Garde-fou double-comptage : lie la recette legacy déjà importée à la vente
      # (idempotent — ne pose le lien que s'il manque). Aucun cas au snapshot réel.
      def after_import_row(record, row, _ref)
        return if row[:revenue_id].blank?
        revenue = LegacyRef.for("revenues", row[:revenue_id])&.new_record
        revenue.update_column(:shop_sale_id, record.id) if revenue.is_a?(::Revenue) && revenue.shop_sale_id.nil?
      end

      def cents(value) = value.blank? ? 0 : (BigDecimal(value.to_s) * 100).round
    end
  end
end
