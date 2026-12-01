# Phase 7 — référence bibliographique / lien d'une fiche botanique (polymorphe).
module Plant
  class Reference < ApplicationRecord
    self.table_name = "plant_references"

    scope_regime :global # ISC-204

    belongs_to :target, polymorphic: true, inverse_of: :references

    validates :reference_type, :title, :url, presence: true
  end
end
