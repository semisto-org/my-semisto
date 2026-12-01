module Plant
  # Palette végétale d'un membre : une liste nommée d'espèces, composée depuis la
  # base de données botanique du portail. Member-scopée et cross-hub, comme la
  # botanique qu'elle référence.
  #
  # À ne pas confondre avec `Palette` (recordable d'un projet design, Conceptio) :
  # celle-ci est l'outil personnel du concepteur, pas la palette d'un projet client.
  #
  # Le partage donne les PLEINES permissions au destinataire (exigence Michael) : il
  # ajoute, retire, renomme et partage à son tour. La seule asymétrie est la
  # suppression de la palette, réservée au propriétaire — un collaborateur qui se
  # retire ne doit pas emporter le travail des autres.
  class Palette < ApplicationRecord
    self.table_name = "plant_palettes"

    belongs_to :member
    scope_regime :member # ISC-204 — donnée member-scopée (My Semisto)

    has_many :entries, -> { ordered }, class_name: "Plant::PaletteEntry",
             foreign_key: :palette_id, dependent: :destroy, inverse_of: :palette
    has_many :species, through: :entries
    has_many :shares, class_name: "Plant::PaletteShare",
             foreign_key: :palette_id, dependent: :destroy, inverse_of: :palette
    has_many :collaborators, through: :shares, source: :member

    validates :name, presence: true, length: { maximum: 120 }

    scope :recent, -> { order(updated_at: :desc) }

    # Les palettes qu'un membre peut ouvrir : les siennes ET celles qu'on lui a
    # partagées. Une seule requête — c'est la liste affichée dans « Mes palettes ».
    def self.accessible_by(member)
      where(member_id: member.id)
        .or(where(id: Plant::PaletteShare.where(member_id: member.id).select(:palette_id)))
    end

    def owner?(member) = member_id == member&.id

    def shared_with?(member) = shares.exists?(member_id: member&.id)

    # Pleines permissions : propriétaire ou destinataire d'un partage.
    def editable_by?(member) = owner?(member) || shared_with?(member)

    # Ajoute une espèce, éventuellement précisée par un cultivar (idempotent :
    # deux clics n'empilent pas deux lignes).
    def add_species(species, added_by:, variety: nil)
      entries.create_with(added_by_id: added_by&.id, position: next_position)
             .find_or_create_by!(species_id: species.id, variety_id: variety&.id)
    rescue ActiveRecord::RecordNotUnique
      entries.find_by!(species_id: species.id, variety_id: variety&.id)
    end

    # Ajoute un cultivar : l'espèce se déduit de lui, on ne peut pas se tromper.
    def add_variety(variety, added_by:) = add_species(variety.species, added_by: added_by, variety: variety)

    def includes_species?(species) = entries.exists?(species_id: species&.id)
    def includes_variety?(variety) = entries.exists?(variety_id: variety&.id)

    def analysis = ::Plant::PaletteAnalysis.new(self)

    # Répartition par strate — la lecture qu'un concepteur fait de sa palette :
    # une forêt comestible a besoin de chaque étage, pas de dix arbustes.
    def strata_breakdown
      species.group_by { |s| Plant::Vocabulary.canonical(:plant_type, s.plant_type) || "other" }
             .transform_values(&:size)
    end

    private

    def next_position = (entries.maximum(:position) || 0) + 1
  end
end
