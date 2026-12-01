module Plant
  # Une plante dans une palette : une espèce, éventuellement précisée par un
  # CULTIVAR, en une certaine quantité. Porte qui l'a ajoutée (une palette
  # partagée garde la trace de chaque main) et la note du concepteur — « bord
  # nord, à 4 m du pommier » est ce qui transforme une liste en plan.
  #
  # L'espèce nue et ses cultivars cohabitent volontairement dans une même
  # palette : on veut « un pommier de semis, plus Boskoop, plus Reinette ».
  class PaletteEntry < ApplicationRecord
    self.table_name = "plant_palette_entries"

    belongs_to :palette, class_name: "Plant::Palette", inverse_of: :entries
    belongs_to :species, class_name: "Plant::Species"
    belongs_to :variety, class_name: "Plant::Variety", optional: true
    belongs_to :added_by, class_name: "Member", optional: true

    scope_regime :member, via: :palette # hérite le member-scope de la palette

    scope :ordered, -> { order(:position, :id) }

    validates :quantity, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: 999 }
    validates :species_id, uniqueness: { scope: %i[palette_id variety_id] }
    validate :variety_belongs_to_species

    # Le nom qu'on lit dans la palette : le cultivar quand il y en a un, c'est lui
    # qu'on commande et qu'on plante.
    def display_name = variety&.latin_name.presence || species.latin_name

    private

    def variety_belongs_to_species
      return if variety.nil? || variety.species_id == species_id

      errors.add(:variety, :invalid)
    end
  end
end
