# 2026-10-23 — un AUTEUR d'un carnet : un membre de Semisto, à sa place dans
# l'ordre des signatures.
class CarnetAuthor < ApplicationRecord
  belongs_to :carnet, inverse_of: :carnet_authors
  scope_regime :hub, via: :carnet # ISC-204
  belongs_to :member

  validates :member_id, uniqueness: { scope: :carnet_id }
end
