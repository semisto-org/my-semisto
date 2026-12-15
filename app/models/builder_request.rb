# Le Terranova Builder a été retiré le 2026-12-15 (décision de Michael). Ce
# modèle ne reste que le temps de vider les données existantes avec
# `bin/rails builder:remove_product_hub` : les recordings déjà en base portent
# encore `recordable_type = "BuilderRequest"`, et la spine doit pouvoir les
# charger pour les détruire proprement. Une fois la tâche passée en production,
# ce fichier, `BuilderVote`, `BuilderRequestTag` et leurs tables s'en vont.
class BuilderRequest < ApplicationRecord
  include Recordable

  has_rich_text :body
  has_rich_text :builder_notes

  has_many :votes, class_name: "BuilderVote", dependent: :delete_all
  has_many :builder_request_tags, dependent: :delete_all
  has_many :duplicates, class_name: "BuilderRequest", foreign_key: :merged_into_id,
           inverse_of: false, dependent: :nullify
end
