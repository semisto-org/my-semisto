# Epic #355 — Phase 6. Demande « devenir membre effectif » d'une adhésion : déposée
# depuis le profil My Semisto, décidée à l'AG (l'AG accepte les nouveaux effectifs —
# décision epic n°6). Patron référentiel hub-scopé (PAS un recordable, hors API).
class EffectifRequest < ApplicationRecord
  STATUSES = %w[pending accepted declined].freeze

  belongs_to :hub
  belongs_to :member_enrollment
  scope_regime :hub # ISC-204

  validates :status, inclusion: { in: STATUSES }
  # Jamais deux demandes en attente pour la même adhésion (règle epic).
  validates :member_enrollment_id, uniqueness: { conditions: -> { where(status: "pending") }, if: :pending? }

  scope :pending, -> { where(status: "pending") }

  def pending? = status == "pending"

  # Acceptation — chemin canonique : passe l'adhésion en effectif à la date de l'AG
  # (journalisé via change_type!, P1) et clôt la demande.
  def accept!(effective_on: Date.current)
    transaction do
      member_enrollment.change_type!("effectif", effective_on: effective_on)
      update!(status: "accepted", decided_on: effective_on)
    end
  end

  def decline!(on: Date.current)
    update!(status: "declined", decided_on: on)
  end
end
