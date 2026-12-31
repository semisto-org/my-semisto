# 2026-10-23 — une LECTURE d'un carnet : un membre a ouvert la liseuse. Jamais
# pendant une prise d'identité (l'admin qui regarde à la place d'un membre ne
# fabrique pas une lecture qui n'a pas eu lieu).
class NotebookRead < ApplicationRecord
  self.table_name = "carnet_reads" # the column and table names stay as they were
  belongs_to :notebook, foreign_key: :carnet_id, inverse_of: :reads
  scope_regime :hub, via: :notebook # ISC-204
  belongs_to :member
end
