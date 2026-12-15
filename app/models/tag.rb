# Étiquette réutilisable, scopée au hub (name unique par hub). Aucun gem (stack figée).
class Tag < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204

  has_many :contact_tags, dependent: :destroy
  has_many :contacts, through: :contact_tags

  validates :name, presence: true, uniqueness: { scope: :hub_id, case_sensitive: false }
end
