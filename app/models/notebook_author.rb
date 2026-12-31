# 2026-10-23 — un AUTEUR d'un carnet : un membre de Semisto, à sa place dans
# l'ordre des signatures.
class NotebookAuthor < ApplicationRecord
  self.table_name = "carnet_authors" # the column and table names stay as they were
  belongs_to :notebook, foreign_key: :carnet_id, inverse_of: :notebook_authors
  scope_regime :hub, via: :notebook # ISC-204
  belongs_to :member

  validates :member_id, uniqueness: { scope: :carnet_id }
end
