module Nursery
  # P.2 — une ligne du panier serveur : un lot (StockBatch) × une quantité. Bornée
  # 1–200 (borne legacy) ET capée au disponible pour les sites `platform` ; les
  # sites partenaires `manual` masquent leurs quantités (dispo oui/non), donc AUCUN
  # cap n'y est applicable. Aucun snapshot ici (le panier est volatil) — les
  # snapshots dénormalisés naissent sur Nursery::OrderLine au checkout.
  class CartItem < ApplicationRecord
    self.table_name = "nursery_cart_items"

    MAX_QUANTITY = Nursery::OrderLine::MAX_QUANTITY # 200

    belongs_to :cart, class_name: "Nursery::Cart", inverse_of: :cart_items
    belongs_to :stock_batch, class_name: "Nursery::StockBatch"
    scope_regime :member, via: :cart # ISC-204 — hérite le member-scope du panier

    before_validation :cap_to_stock

    validates :quantity, numericality: {
      only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_QUANTITY
    }
    # Réseau Semisto (bug Michael 2026-07-11) : on ne peut AJOUTER au panier membre
    # qu'un lot RÉELLEMENT au catalogue (site `nursery_type: "semisto"`, statut
    # catalogue, non supprimé). Garde AU MODÈLE (doctrine projet : jamais
    # controller-only) — un POST direct sur un lot partenaire est refusé ici même,
    # via la source de vérité unique `MySemisto::NurseryCatalog.includes_batch?`.
    # `on: :create` : un lot DÉJÀ au panier puis sorti du catalogue n'empêche pas
    # d'afficher/vider le panier (résilience), il ne peut simplement plus s'ajouter.
    validate :stock_batch_in_member_catalog, on: :create

    delegate :site, :species, :variety, :container, to: :stock_batch, allow_nil: true

    def unit_price_cents = stock_batch&.price_cents.to_i
    def total_cents      = unit_price_cents * quantity.to_i
    def total_euros      = total_cents / 100.0

    # Le lot masque-t-il ses quantités (site partenaire manual) → on ne cape pas.
    def quantity_hidden? = site&.hides_quantities?

    private

    # Cap au disponible pour les sites platform (jamais au-dessus du stock réel) ;
    # pas de cap si le site masque ses quantités.
    def cap_to_stock
      return if stock_batch.nil? || quantity_hidden?

      avail = stock_batch.available_quantity.to_i
      self.quantity = avail if avail.positive? && quantity.to_i > avail
    end

    def stock_batch_in_member_catalog
      return if MySemisto::NurseryCatalog.includes_batch?(stock_batch)

      errors.add(:stock_batch, :not_in_catalog)
    end
  end
end
