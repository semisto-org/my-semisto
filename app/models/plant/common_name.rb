# Phase 7 — nom vernaculaire d'une fiche botanique (target polymorphe).
module Plant
  class CommonName < ApplicationRecord
    self.table_name = "plant_common_names"

    scope_regime :global
    include AccentInsensitive # ISC-204

    belongs_to :target, polymorphic: true, inverse_of: :common_names

    validates :language, :name, presence: true
  end
end
