module Plant
  # Partage d'une palette avec un autre membre du portail. Le destinataire la
  # retrouve dans sa liste et y a les pleines permissions.
  class PaletteShare < ApplicationRecord
    self.table_name = "plant_palette_shares"

    belongs_to :palette, class_name: "Plant::Palette", inverse_of: :shares
    belongs_to :member
    belongs_to :shared_by, class_name: "Member", optional: true

    scope_regime :member, via: :palette

    validates :member_id, uniqueness: { scope: :palette_id }
    validate :not_the_owner

    private

    # Partager avec le propriétaire n'a pas de sens et créerait une ligne fantôme
    # dans sa propre liste.
    def not_the_owner
      errors.add(:member, :invalid) if palette && member_id == palette.member_id
    end
  end
end
