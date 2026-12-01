# Étiquette réutilisable, scopée au hub (name unique par hub). Aucun gem (stack figée).
class Tag < ApplicationRecord
  belongs_to :hub
  scope_regime :hub # ISC-204

  has_many :contact_tags, dependent: :destroy
  has_many :contacts, through: :contact_tags

  # ISC-1150 (#1183) — la seconde jointure, celle du Terranova Builder. UNE
  # JOINTURE PAR USAGE (pas de tagging polymorphe) : c'est la convention déjà
  # tenue par `contact_tags`, et elle vaut d'être répétée plutôt que généralisée
  # — chaque usage garde ses index et ses gardes.
  has_many :builder_request_tags, dependent: :destroy
  has_many :builder_requests, through: :builder_request_tags

  validates :name, presence: true, uniqueness: { scope: :hub_id, case_sensitive: false }
end
