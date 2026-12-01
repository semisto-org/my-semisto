module Plant
  # ISC-803/804 — une proposition de Nova sur une fiche du catalogue : un champ,
  # une valeur sourcée, en attente d'un contributeur. L'esprit recording tient
  # ici : Nova PROPOSE, un humain écrit. Accepter recopie la valeur dans la
  # fiche et trace l'Event au nom du relecteur ; refuser ne touche à rien.
  class Suggestion < ApplicationRecord
    self.table_name = "plant_suggestions"

    scope_regime :global # couche J — catalogue partagé, pas de hub

    # Les champs que Nova a le droit de proposer : les colonnes RÉELLES derrière
    # les douze critères de conception (Knowledge::DESIGN_FIELDS traduit
    # height/spread en colonnes) — liste close, jamais un nom de colonne libre.
    FIELDS = %w[plant_type height_max_cm spread_max_cm hardiness exposures
                soil_moisture edible_parts harvest_months foliage_type
                life_cycle fertility eco_services_provided].freeze

    STATUSES = %w[pending accepted rejected].freeze
    # ISC-1495 — combler un critère muet, ou corriger une valeur qu'une source
    # contredit (la valeur remplacée est gardée dans `previous_value`).
    KINDS = %w[fill correction].freeze
    # ISC-1501 — le seuil de « tout accepter » : au-delà, les sources étaient
    # nettes et concordantes. En dessous, une personne regarde.
    CONFIDENT = 0.9

    belongs_to :target, polymorphic: true
    belongs_to :proposed_by, class_name: "User", optional: true
    belongs_to :reviewed_by, class_name: "User", optional: true
    belongs_to :documentation, class_name: "Plant::Documentation", optional: true, inverse_of: :suggestions

    validates :field, presence: true, inclusion: { in: FIELDS }
    validates :status, inclusion: { in: STATUSES }
    validates :value, presence: true
    validates :kind, inclusion: { in: KINDS }

    scope :pending, -> { where(status: "pending") }
    scope :recent, -> { order(created_at: :desc) }
    scope :confident, -> { where(confidence: CONFIDENT..) }

    # Le filtre de l'espace « À valider » (`?field=`, `?kind=`) — listes closes,
    # une valeur hors liste ne filtre pas. Partagé par l'écran et l'API.
    def self.filtered(field: nil, kind: nil)
      scope = all
      scope = scope.where(field: field) if FIELDS.include?(field)
      scope = scope.where(kind: kind) if KINDS.include?(kind)
      scope
    end

    # ISC-1501 — tout accepter au-dessus du seuil, dans `scope`. Chaque
    # acceptation passe par `accept!` : même écriture, même Event au nom du
    # relecteur qu'un clic sur « Accepter ». Une valeur que la fiche refuse reste
    # en attente, comptée à part. Rend `[acceptées, refusées]`.
    def self.accept_confident!(scope, by:)
      accepted = refused = 0
      scope.pending.confident.includes(:target).find_each do |suggestion|
        suggestion.accept!(by: by)
        accepted += 1
      rescue ActiveRecord::RecordInvalid
        refused += 1
      end
      [ accepted, refused ]
    end

    def correction? = kind == "correction"

    def pending? = status == "pending"

    # Accepter, c'est ÉCRIRE : la valeur part dans la colonne de la fiche (cast
    # ActiveRecord — jsonb a gardé le type), la proposition se fige, et l'Event
    # porte le nom du relecteur — c'est lui qui engage le catalogue, pas Nova.
    def accept!(by:)
      raise ArgumentError, "déjà revue" unless pending?

      transaction do
        target.update!(field => value)
        update!(status: "accepted", reviewed_by: by, reviewed_at: Time.current)
        Event.create!(actor: by, target: target, action: "planto.updated",
                      details: { field: field, via: "nova_suggestion", suggestion_id: id })
      end
    end

    def reject!(by:)
      raise ArgumentError, "déjà revue" unless pending?

      update!(status: "rejected", reviewed_by: by, reviewed_at: Time.current)
    end
  end
end
