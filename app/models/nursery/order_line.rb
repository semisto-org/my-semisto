require "bigdecimal"
require "bigdecimal/util"

module Nursery
  # P.1 — une LIGNE de commande. DÉNORMALISÉE (invariant legacy §1) : elle fige un
  # SNAPSHOT (site/espèce/variété/contenant/prix) au moment de la commande — l'historique
  # ne bouge pas si le lot change ensuite. Hub-scopée VIA la commande (patron via:).
  # Exclue de l'API polymorphe (registre ISC-224). Semos porté mais INERTE en v1.
  #
  # `reserved_quantity` trace ce que CETTE ligne a effectivement immobilisé sur son lot
  # (0 tant que la commande n'est pas passée en `processing`, ou si le lot manquait de
  # stock) : c'est ce qui rend la consommation au retrait et la libération à l'annulation
  # EXACTES et idempotentes.
  class OrderLine < ApplicationRecord
    self.table_name = "nursery_order_lines"

    MAX_QUANTITY = 200 # borne legacy (1–200/ligne)

    belongs_to :order, class_name: "Nursery::Order", inverse_of: :order_lines
    belongs_to :stock_batch, class_name: "Nursery::StockBatch"
    belongs_to :site, class_name: "Nursery::Site"
    scope_regime :hub, via: :order # ISC-204 — hub atteint via la commande
    has_one :hub, through: :order

    before_validation :apply_snapshots, on: :create
    before_validation :compute_totals

    validates :quantity, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_QUANTITY }
    validates :reserved_quantity, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
    validates :unit_price_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

    def unit_price_euros = unit_price_cents / 100.0

    def unit_price_euros=(value)
      self.unit_price_cents = value.blank? ? 0 : (BigDecimal(value.to_s.tr(",", ".").strip) * 100).round
    rescue ArgumentError
      self.unit_price_cents = 0
    end

    def total_euros = total_cents / 100.0

    # ── Réservation (pilotée par la machine d'états de Nursery::Order) ──────────

    # Réserve la quantité demandée sur le lot SI le disponible suffit : available−,
    # reserved+, et fige `reserved_quantity`. Renvoie false (ligne NON servable) sans
    # rien immobiliser si le stock manque — le legacy skippait en silence, on remonte.
    def reserve_from_batch!
      batch = stock_batch
      return false if batch.available_quantity < quantity

      batch.update!(
        available_quantity: batch.available_quantity - quantity,
        reserved_quantity:  batch.reserved_quantity + quantity
      )
      update!(reserved_quantity: quantity)
      true
    end

    # Retrait : la marchandise quitte la pépinière → on consomme le réservé (le
    # disponible a déjà été décrémenté à la réservation).
    def consume_reservation!
      return if reserved_quantity.zero?
      stock_batch.update!(reserved_quantity: stock_batch.reserved_quantity - reserved_quantity)
    end

    # Annulation : on relâche l'immobilisé — available+, reserved− — et on remet la
    # ligne à 0 (idempotent : une ligne jamais réservée est un no-op).
    def release_reservation!
      return if reserved_quantity.zero?
      stock_batch.update!(
        available_quantity: stock_batch.available_quantity + reserved_quantity,
        reserved_quantity:  stock_batch.reserved_quantity - reserved_quantity
      )
      update!(reserved_quantity: 0)
    end

    private

    # Fige le snapshot dénormalisé depuis le lot (les libellés voyagent avec la ligne).
    def apply_snapshots
      batch = stock_batch
      return if batch.nil?

      self.site        ||= batch.site
      self.site_name      = batch.site&.display_name.to_s if site_name.blank?
      self.species_name   = batch.species&.display_name.to_s if species_name.blank?
      self.variety_name   = batch.variety&.display_name.to_s if variety_name.blank?
      self.container_name = batch.container&.display_name.to_s if container_name.blank?
      self.unit_price_cents = batch.price_cents.to_i if unit_price_cents.to_i.zero? && batch.price_cents
    end

    def compute_totals
      self.total_cents = unit_price_cents.to_i * quantity.to_i
      self.total_semos = unit_price_semos.to_i * quantity.to_i
    end
  end
end
