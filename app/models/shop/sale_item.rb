# Administratio · Comptoir (8.3b) — une LIGNE de vente. Snapshot du produit au moment
# de la vente (nom, prix TTC, taux TVA) : la ligne survit à la modification/suppression
# du produit. Annexe de `Shop::Sale` (scope hub hérité via la vente). total = qté × PU.
module Shop
  class SaleItem < ApplicationRecord
    self.table_name = "shop_sale_items"
    include MontantsSaisis

    belongs_to :sale, class_name: "Shop::Sale", foreign_key: :shop_sale_id, inverse_of: :items
    belongs_to :product, class_name: "Shop::Product", foreign_key: :shop_product_id, optional: true
    scope_regime :hub, via: :sale # ISC-204 — hub atteint via la vente

    before_validation :snapshot_from_product, on: :create
    before_validation :compute_total

    validates :product_name, presence: true
    validates :quantity, numericality: { only_integer: true, greater_than: 0 }
    validates :unit_price_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
    validates :vat_rate, presence: true
    # Isolation (ISC-204) : une ligne ne vend jamais le produit d'un autre hub.
    validate :product_in_hub
    # Corrigé à la main (édition d'une vente) : un taux configuré sur le hub. Les
    # lignes importées gardent le leur tant qu'on n'y touche pas.
    validates :vat_rate, inclusion: { in: ->(item) { item.sale&.hub&.vat_rate_options || [] } },
                         if: -> { persisted? && will_save_change_to_vat_rate? }

    # Prix unitaire TTC en euros (saisie FR « 12,50 » ; stockage en cents).
    def unit_price_euros = unit_price_cents ? unit_price_cents / 100.0 : nil

    # Lu par `MontantSaisi` (« 1 234,56 », « 12.345,67 ») ; illisible, la ligne
    # est refusée (`montant_illisible`) au lieu de garder un prix faux. Vide : nil.
    def unit_price_euros=(value)
      if value.blank?
        lire_montant(:unit_price_euros, nil)
        self.unit_price_cents = nil
      else
        cents = lire_montant(:unit_price_euros, value)
        self.unit_price_cents = cents if cents
      end
    end

    private

    def product_in_hub
      errors.add(:product, :invalid) if product && sale && product.hub_id != sale.hub_id
    end

    # À la création depuis le comptoir, la ligne ne porte que le produit + la
    # quantité : on fige nom/prix/TVA depuis le produit. Un import fournit ces
    # champs explicitement (`||=` ne les écrase pas).
    def snapshot_from_product
      return unless product
      self.product_name    ||= product.name
      self.unit_price_cents ||= product.price_cents
      self.vat_rate        ||= product.vat_rate
    end

    def compute_total
      self.total_cents = quantity.to_i * unit_price_cents.to_i
    end
  end
end
