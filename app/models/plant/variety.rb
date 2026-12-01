# Phase 7 (couche J) — une VARIÉTÉ / cultivar d'une espèce (ex. Malus domestica
# 'Reinette'). Feuille de la hiérarchie. Donnée GLOBALE (aucun hub).
module Plant
  class Variety < ApplicationRecord
    self.table_name = "plant_varieties"

    scope_regime :global
    include AccentInsensitive
    include JsonbStructure

    # Même invariant que l'espèce (cf. JsonbStructure).
    jsonb_structure :characteristics, :labels # ISC-204
    include BotanicalAnnexes

    belongs_to :species, class_name: "Plant::Species", optional: true, inverse_of: :varieties

    validates :latin_name, presence: true
    validates :taste_rating, inclusion: { in: 1..5 }, allow_nil: true

    scope :alphabetical, -> { order(Arel.sql("LOWER(latin_name)")) }

    # Même correctif que Plant::Species.matching : sous-requête (pas de DISTINCT)
    # pour rester compatible avec l'ORDER BY LOWER(latin_name) du tableur.
    scope :matching, ->(q) {
      named = Plant::CommonName.where(target_type: name)
                               .where(*Plant::CommonName.ilike_unaccent("plant_common_names.name", q))
                               .select(:target_id)
      where(*ilike_unaccent([ "plant_varieties.latin_name", "plant_varieties.common_names_fr" ], q)).or(where(id: named))
    }

    def to_param = "#{id}-#{latin_name.parameterize}"
    def display_name = latin_name
    def genus = species&.genus

    # Le catalogue porte souvent le seul nom de CULTIVAR en `latin_name`
    # (« Titania », « Alba ») — le latin complet se compose avec l'espèce.
    # Déjà complet quand il commence par le genre (« Akebia quinata Alba »).
    def full_latin_name
      return latin_name unless species
      genus_word = species.latin_name.split.first.to_s.downcase
      return latin_name if latin_name.downcase.start_with?(genus_word)
      "#{species.latin_name} '#{latin_name}'"
    end
    def primary_common_name
      common_names_fr.presence || common_names_in("fr").first&.name
    end
  end
end
