# Administratio · Comptoir (8.3b) — un PRODUIT du comptoir. Prix stocké TTC (le prix
# affiché en rayon ; fidèle au legacy `shop_products.unit_price`), taux de TVA validé
# contre la config du hub (ISC-222), stock. Référentiel hub-scopé (patron finances,
# EXCLU de l'API polymorphe) : PAS un recordable. Montants en cents.
module Shop
  class Product < ApplicationRecord
    self.table_name = "shop_products"
    require "bigdecimal"
    require "bigdecimal/util"

    STOCK_KINDS = %w[owned consignment].freeze

    belongs_to :hub
    scope_regime :hub # ISC-204
    has_many :sale_items, class_name: "Shop::SaleItem", foreign_key: :shop_product_id, dependent: :nullify

    validates :name, presence: true
    # ISC-222 — taux valides = ceux configurés sur le hub (+ exempt/intracom).
    validates :vat_rate, inclusion: { in: ->(product) { product.hub&.vat_rate_options || [] } }
    validates :stock_kind, inclusion: { in: STOCK_KINDS }
    validates :stock_quantity, numericality: { only_integer: true }
    validates :price_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

    scope :active,  -> { where(active: true) }
    scope :ordered, -> { order(:name) }

    def in_stock? = stock_quantity.to_i.positive?
    def consignment? = stock_kind == "consignment"

    # ── Prix TTC en euros (affichage/saisie FR ; stockage en cents) ─────────────
    def price_euros = price_cents ? price_cents / 100.0 : nil

    def price_euros=(value)
      self.price_cents = value.blank? ? 0 : (BigDecimal(value.to_s.tr(",", ".").strip) * 100).round
    rescue ArgumentError
      self.price_cents = 0
    end
  end
end
