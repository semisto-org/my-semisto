# 2026-10-23 — Carnets, phase 2 : le vote d'un membre pour une demande de
# carnet. Un vote par membre et par demande.
class CarnetRequestVote < ApplicationRecord
  belongs_to :carnet_request, inverse_of: :votes
  scope_regime :hub, via: :carnet_request # ISC-204
  belongs_to :member

  validates :member_id, uniqueness: { scope: :carnet_request_id }
end
