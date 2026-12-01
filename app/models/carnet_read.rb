# 2026-10-23 — une LECTURE d'un carnet : un membre a ouvert la liseuse. Jamais
# pendant une prise d'identité (l'admin qui regarde à la place d'un membre ne
# fabrique pas une lecture qui n'a pas eu lieu).
class CarnetRead < ApplicationRecord
  belongs_to :carnet, inverse_of: :reads
  scope_regime :hub, via: :carnet # ISC-204
  belongs_to :member
end
