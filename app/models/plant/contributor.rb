# Phase 7 — un CONTRIBUTEUR du catalogue Planto (auteur des photos et notes de
# terrain). Attribution des annexes ; donnée GLOBALE.
module Plant
  class Contributor < ApplicationRecord
    self.table_name = "plant_contributors"

    scope_regime :global # ISC-204

    has_many :photos, class_name: "Plant::Photo", foreign_key: :contributor_id, dependent: :nullify
    has_many :notes,  class_name: "Plant::Note",  foreign_key: :contributor_id, dependent: :nullify

    validates :name, :joined_at, presence: true

    def display_name = name
  end
end
