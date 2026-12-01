module Nursery
  # P.1 — une PÉPINIÈRE / point de retrait du hub (Nurserio). Référentiel hub-scopé
  # (patron Administratio, exclu de l'API polymorphe — registre ISC-224). `Site` (et
  # non `Nursery`) pour éviter la collision avec le module. Repris du legacy
  # `nursery_nurseries` : les pépinières `integration: manual` (partenaires) masquent
  # leurs quantités au catalogue ; `is_pickup_point` désigne un point de retrait.
  class Site < ApplicationRecord
    self.table_name = "nursery_sites"

    NURSERY_TYPES = %w[semisto partner].freeze
    INTEGRATIONS  = %w[platform manual].freeze

    belongs_to :hub
    scope_regime :hub # ISC-204
    has_many :stock_batches, class_name: "Nursery::StockBatch", dependent: :restrict_with_error
    has_many :orders, class_name: "Nursery::Order", foreign_key: :pickup_site_id, dependent: :restrict_with_error

    validates :name, presence: true
    validates :nursery_type, inclusion: { in: NURSERY_TYPES }
    validates :integration, inclusion: { in: INTEGRATIONS }

    scope :ordered, -> { order(:name) }
    scope :pickup_points, -> { where(is_pickup_point: true) }

    def partner? = nursery_type == "partner"
    # Pépinière partenaire en intégration manuelle : quantités masquées au catalogue
    # (dispo oui/non seulement — invariant legacy §1).
    def hides_quantities? = integration == "manual"
    def display_name = name
  end
end
