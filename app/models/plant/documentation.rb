module Plant
  # ISC-1496 — le passage de Nova sur UNE fiche : quelles sources elle a lues,
  # ce qu'elle y a trouvé, où elle en est. La fiche affiche la dernière, en
  # direct : chaque changement d'état rafraîchit les pages qui la suivent.
  class Documentation < ApplicationRecord
    self.table_name = "plant_documentations"

    scope_regime :global # couche J — catalogue partagé, pas de hub

    STATUSES = %w[queued running done failed].freeze
    IN_FLIGHT = %w[queued running].freeze

    belongs_to :species, class_name: "Plant::Species", inverse_of: :documentations
    belongs_to :batch, class_name: "Plant::DocumentationBatch", optional: true, inverse_of: :documentations
    belongs_to :requested_by, class_name: "User", optional: true
    has_many :suggestions, class_name: "Plant::Suggestion", dependent: :nullify, inverse_of: :documentation

    validates :status, inclusion: { in: STATUSES }

    scope :in_flight, -> { where(status: IN_FLIGHT) }
    scope :finished, -> { where(status: %w[done failed]) }
    scope :recent, -> { order(created_at: :desc) }

    def in_flight? = IN_FLIGHT.include?(status)

    # Mettre une fiche dans la file — une seule documentation en vol par fiche
    # (index unique partiel) : redemander pendant qu'elle cherche ne double rien.
    def self.enqueue!(species, requested_by:, batch: nil)
      documentation = create!(species: species, requested_by: requested_by, batch: batch)
      Planto::DocumentJob.perform_later(documentation.id)
      documentation
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    # La fiche suit sa documentation pas à pas ; l'accueil et l'espace « À
    # valider » ne suivent que les fins (un lot de 200 fiches rafraîchirait
    # sinon mille fois ces pages). `refresh` : chaque page se recharge avec SES
    # droits — les boutons Accepter/Refuser ne voyagent jamais dans le flux.
    after_commit do
      Turbo::StreamsChannel.broadcast_refresh_to(species, :documentation)
      if saved_change_to_status? && !in_flight?
        Turbo::StreamsChannel.broadcast_refresh_to(:planto_documentations)
      end
    end
  end
end
