# Academy (2026-10-22) — un membre INVITÉ à un sondage : il voit le rappel
# « Sondage à répondre » dans My Semisto tant qu'il n'a pas répondu.
class PollInvitation < ApplicationRecord
  belongs_to :poll, inverse_of: :invitations
  scope_regime :hub, via: :poll # ISC-204
  belongs_to :member

  validates :member_id, uniqueness: { scope: :poll_id }
end
