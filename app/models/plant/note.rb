# Phase 7 — note de terrain sur une fiche botanique (polymorphe).
module Plant
  class Note < ApplicationRecord
    self.table_name = "plant_notes"

    scope_regime :global # ISC-204

    belongs_to :target, polymorphic: true, inverse_of: :notes
    belongs_to :contributor, class_name: "Plant::Contributor", optional: true

    validates :content, :language, presence: true
  end
end
