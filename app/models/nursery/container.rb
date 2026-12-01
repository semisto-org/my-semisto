module Nursery
  # P.1 — un CONTENANT de production (« G9 », « C1.3 »…). Référentiel hub-scopé
  # (Nurserio, exclu de l'API — registre ISC-224). `short_name` = libellé affiché sur
  # les cartes/lots ; `sort_order` fixe l'ordre d'affichage. Repris du legacy
  # `nursery_containers`.
  class Container < ApplicationRecord
    self.table_name = "nursery_containers"

    belongs_to :hub
    scope_regime :hub # ISC-204
    has_many :stock_batches, class_name: "Nursery::StockBatch", dependent: :restrict_with_error

    validates :name, presence: true

    scope :ordered, -> { order(:sort_order, :name) }

    # Libellé affiché : short_name si présent, sinon name.
    def display_name = short_name.presence || name
  end
end
