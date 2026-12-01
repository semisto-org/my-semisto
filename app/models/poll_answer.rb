# Academy (2026-10-22) — la réponse d'une personne sur UN créneau (`choice`) ou
# à UNE question (`text`).
class PollAnswer < ApplicationRecord
  CHOICES = %w[yes maybe no].freeze

  belongs_to :poll_response, inverse_of: :answers
  scope_regime :hub, via: :poll_response # ISC-204
  belongs_to :poll_item

  validates :choice, inclusion: { in: CHOICES }, allow_nil: true
  validates :text, length: { maximum: 5000 }
end
