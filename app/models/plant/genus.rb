# Phase 7 (couche J) — un GENRE botanique (Malus, Prunus…). Racine de la
# hiérarchie du catalogue Planto. Donnée GLOBALE (partagée cross-hub, aucun hub).
module Plant
  class Genus < ApplicationRecord
    self.table_name = "plant_genera"

    scope_regime :global
    include AccentInsensitive # ISC-204 — catalogue partagé, aucun hub
    include BotanicalAnnexes

    has_many :species, class_name: "Plant::Species", foreign_key: :genus_id,
                       dependent: :nullify, inverse_of: :genus

    validates :latin_name, presence: true, uniqueness: { case_sensitive: false }

    scope :alphabetical, -> { order(Arel.sql("LOWER(latin_name)")) }

    # Recherche du tableur : nom latin, nom commun dénormalisé, ou nom
    # vernaculaire (annexe, toutes langues). Sous-requête — pas de DISTINCT —
    # pour rester triable par LOWER(latin_name) sous PostgreSQL.
    scope :matching, ->(q) {
      named = Plant::CommonName.where(target_type: name)
                               .where(*Plant::CommonName.ilike_unaccent("plant_common_names.name", q))
                               .select(:target_id)
      where(*ilike_unaccent([ "plant_genera.latin_name", "plant_genera.common_name" ], q)).or(where(id: named))
    }

    # #1323 (ISC-1359) — LE GENRE TAPÉ DANS LA MODALE DE CRÉATION. Le catalogue
    # ne valide que l'unicité insensible à la casse du nom latin : un genre
    # absent se crée plutôt que de bloquer la saisie d'une espèce vue sur le
    # terrain. La comparaison est donc la MÊME que la validation — sinon deux
    # « Diospyros » à la casse près passeraient la porte avant de se faire
    # refuser par l'index.
    def self.find_or_create_by_latin!(name)
      latin = name.to_s.strip
      return nil if latin.blank?
      where("LOWER(latin_name) = LOWER(?)", latin).first || create!(latin_name: latin)
    end

    def to_param = "#{id}-#{latin_name.parameterize}"
    def display_name = latin_name
  end
end
