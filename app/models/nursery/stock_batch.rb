require "bigdecimal"
require "bigdecimal/util"

module Nursery
  # P.1 — un LOT de stock : l'UNITÉ VENDUE de la pépinière (invariant legacy §1).
  # Espèce (+ variété optionnelle) × contenant × site, avec quantités disponible/
  # réservée. Hub-scopé VIA le site (patron Transaction, via: :cash_account). Exclu de
  # l'API polymorphe (registre ISC-224).
  #
  # Amélioration 2026 (§2.2) : la botanique pointe Planto (FK `species`/`variety`
  # internes) — fin des noms dénormalisés comme SOURCE (ils ne survivent qu'en snapshot
  # sur les lignes de commande). Semos porté mais INERTE en v1 (§4 Q3).
  #
  # Réservation : `available_quantity` (réservable au catalogue) et `reserved_quantity`
  # (immobilisé par des commandes en préparation) sont pilotés par la machine d'états
  # de Nursery::Order — jamais écrits directement par le catalogue.
  class StockBatch < ApplicationRecord
    self.table_name = "nursery_stock_batches"

    GROWTH_STAGES = %w[seed seedling young established mature].freeze
    STATUSES      = %w[available in_production sold_out archived].freeze

    belongs_to :site, class_name: "Nursery::Site"
    belongs_to :species, class_name: "Plant::Species"
    belongs_to :variety, class_name: "Plant::Variety", optional: true
    belongs_to :container, class_name: "Nursery::Container", optional: true
    scope_regime :hub, via: :site # ISC-204 — hub atteint via le site
    has_one :hub, through: :site
    # Un lot référencé par une commande ne se détruit pas : l'historique fait foi.
    has_many :order_lines, class_name: "Nursery::OrderLine", dependent: :restrict_with_error

    validates :growth_stage, inclusion: { in: GROWTH_STAGES }
    validates :status, inclusion: { in: STATUSES }
    validates :quantity, :available_quantity, :reserved_quantity,
              numericality: { only_integer: true, greater_than_or_equal_to: 0 }
    validates :price_cents, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, allow_nil: true
    # Invariant legacy §1 : une date OU une étiquette de disponibilité est requise en
    # production (« Disponible {date|étiquette} »).
    validate :availability_declared_when_in_production

    scope :kept, -> { where(deleted_at: nil) }
    scope :discarded, -> { where.not(deleted_at: nil) }
    scope :available, -> { kept.where(status: "available") }
    # Réseau Semisto (bug Michael 2026-07-11) : le catalogue MEMBRE ne montre QUE les
    # lots des pépinières `nursery_type: "semisto"`. Les sites partenaires (`partner`,
    # ex. « Arbuste Fruitier ») restent gérés côté back-office (Nurserio) mais NE
    # FUITENT PAS au portail. Règle principielle (par type de site, pas par nom),
    # posée AU MODÈLE : miroir de MySemisto::NurseryCatalog::CATALOG_STATUSES, elle
    # borne le catalogue, le panier ET la garde d'ajout — une seule source de vérité.
    scope :in_member_catalog, lambda {
      kept.where(status: MySemisto::NurseryCatalog::CATALOG_STATUSES)
          .where(site_id: Nursery::Site.where(nursery_type: "semisto").select(:id))
    }

    def discarded? = deleted_at.present?

    # Retrait NON destructif (soft-delete) : l'historique des commandes subsiste. La
    # destruction dure est refusée dès qu'une ligne référence le lot (restrict).
    def soft_delete!
      update!(deleted_at: Time.current)
    end

    # ── Prix en euros (saisie/affichage FR ; stockage en cents) ────────────────
    def price_euros = price_cents ? price_cents / 100.0 : nil

    def price_euros=(value)
      self.price_cents = value.blank? ? nil : (BigDecimal(value.to_s.tr(",", ".").strip) * 100).round
    rescue ArgumentError
      self.price_cents = nil
    end

    def display_name = variety&.display_name.presence || species&.display_name

    private

    def availability_declared_when_in_production
      return unless status == "in_production"
      return if expected_availability_on.present? || availability_label.present?

      errors.add(:base, I18n.t("nurserio.stock_batch.err_availability_required",
        default: "une date ou une étiquette de disponibilité est requise en production"))
    end
  end
end
