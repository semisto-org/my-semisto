# Semisto Experience (2026-10-08) — UN MESSAGE passé par le relais d'une
# inscription, dans un sens ou dans l'autre. On en garde le texte (sans les
# pièces jointes, transmises mais pas stockées) : c'est le fil que le formateur
# relit dans My Semisto, et la trace en cas de litige.
class ExperienceMessage < ApplicationRecord
  DIRECTIONS = %w[to_trainer to_participant].freeze
  MAX_BODY = 20_000

  belongs_to :hub
  scope_regime :hub # ISC-204
  belongs_to :experience_relay
  # La coordination qui a répondu depuis Academio à la place du formateur
  # (2026-10-12) ; vide pour le formateur et pour les messages reçus par email.
  belongs_to :author, class_name: "User", optional: true

  normalizes :subject, with: ->(s) { s.to_s.strip.first(160) }

  validates :direction, inclusion: { in: DIRECTIONS }
  validates :body, presence: true, length: { maximum: MAX_BODY }

  scope :chronological, -> { order(:created_at, :id) }

  def to_trainer? = direction == "to_trainer"
  def by_coordination? = author_id.present?
end
