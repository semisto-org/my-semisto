# 2026-10-23 — Carnets, phase 2 : le vote d'un membre pour une demande de
# carnet. Un vote par membre et par demande.
class NotebookRequestVote < ApplicationRecord
  self.table_name = "carnet_request_votes" # the column and table names stay as they were
  belongs_to :notebook_request, foreign_key: :carnet_request_id, inverse_of: :votes
  scope_regime :hub, via: :notebook_request # ISC-204
  belongs_to :member

  validates :member_id, uniqueness: { scope: :carnet_request_id }
end
