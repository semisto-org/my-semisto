# Phase 7 (couche J) — une ESPÈCE botanique. Cœur du catalogue Planto : porte la
# richesse de la fiche (port, ressources, écosystème, conditions, calendrier,
# précautions) reprise de l'ancienne app. Donnée GLOBALE (aucun hub). La partie
# « palette / constructeur » du legacy n'est PAS reprise.
module Plant
  class Species < ApplicationRecord
    self.table_name = "plant_species"

    scope_regime :global
    include AccentInsensitive # ISC-204
    include BotanicalAnnexes
    include JsonbStructure

    # Les colonnes multi-valeurs portent leur STRUCTURE, jamais le texte qui la
    # décrit : sans cet invariant, un import legacy range « ["fruit"] » en chaîne
    # et toute recherche à facettes cesse silencieusement de matcher.
    jsonb_structure :eco_services_needed, :eco_services_provided, :edible_parts, :exposures,
                    :flower_colors, :flowering_months, :fruiting_months, :harvest_months,
                    :native_countries, :planting_seasons, :propagation_methods, :pruning_months,
                    :soil_ph, :soil_texture, :soil_types, :specific_pollinators, :transformations
    jsonb_structure :resource_parts, :toxicity, default: {}

    # Vocabulaires (repris du legacy) — servent aux libellés FR et aux formulaires.
    PLANT_TYPES        = %w[tree shrub small-shrub climber herbaceous ground-cover].freeze
    STRATES            = %w[canopy tree shrub low vine ground-cover aquatic subterranean].freeze
    SUCCESSIONAL_ROLES = %w[pioneer nurse climax].freeze
    FOLIAGE_TYPES      = %w[deciduous semi-evergreen evergreen marcescent].freeze
    LIFE_CYCLES        = %w[annual biennial perennial].freeze
    GROWTH_RATES       = %w[slow medium fast slow-start fast-start].freeze
    ROOT_SYSTEMS       = %w[taproot fibrous spreading shallow deep].freeze
    FERTILITY          = %w[self-fertile self-sterile partially-self-fertile dioecious].freeze
    POLLINATION_TYPES  = %w[insect wind self bird].freeze
    SOIL_MOISTURES     = %w[dry moist wet waterlogged].freeze
    SOIL_RICHNESS      = %w[poor moderate rich very-rich].freeze
    RESOURCE_CATEGORIES = %w[edible aromatic medicinal fiber sensory animal].freeze
    PLANT_PARTS        = %w[fruit flower leaf seed root bark sap stem].freeze

    belongs_to :genus, class_name: "Plant::Genus", optional: true, inverse_of: :species
    has_many :varieties, class_name: "Plant::Variety", foreign_key: :species_id,
                         dependent: :destroy, inverse_of: :species

    # ISC-1496 — les passages de Nova sur la fiche (sources lues, état, erreur).
    has_many :documentations, class_name: "Plant::Documentation", dependent: :destroy, inverse_of: :species

    has_one_attached :silhouette_illustration

    validates :latin_name, presence: true, uniqueness: { case_sensitive: false }
    validates :plant_type, presence: true
    validates :edible_rating, inclusion: { in: 1..5 }, allow_nil: true
    validates :medicinal_rating, inclusion: { in: 1..5 }, allow_nil: true

    # #1323 (ISC-1359) — LA STRATE PROPOSÉE D'APRÈS LE PORT, pour le formulaire
    # court de création depuis la palette. Le vocabulaire `STRATES` de l'espèce
    # n'est PAS celui de `PaletteItem::STRATA` (« low » ici, « herbaceous » là) :
    # d'où une table à part, et pas un emprunt qui rangerait l'herbacée dans une
    # strate que le catalogue ne connaît pas.
    STRATE_BY_PLANT_TYPE = {
      "tree" => "tree", "shrub" => "shrub", "small-shrub" => "shrub",
      "climber" => "vine", "herbaceous" => "low", "ground-cover" => "ground-cover",
      "aquatic" => "aquatic"
    }.freeze

    def self.strate_for_plant_type(plant_type) = STRATE_BY_PLANT_TYPE[plant_type.to_s]

    scope :alphabetical, -> { order(Arel.sql("LOWER(latin_name)")) }
    scope :edible, -> { where.not(edible_rating: nil) }

    # Comestible AU SENS DU CATALOGUE : une note d'intérêt (198 fiches) OU des
    # parties comestibles renseignées (580). Le filtre ne portait que sur la note
    # et masquait donc 386 fiches documentées comestibles — dans une base de
    # forêts comestibles, c'est l'inverse du service rendu.
    scope :edible_documented, -> { where("edible_rating IS NOT NULL OR jsonb_array_length(edible_parts) > 0") }

    # Une fiche qui porte au moins un constat : relue par Nova, ou pourvue d'une
    # mesure que personne n'invente (hauteur, emprise, rusticité). Les 428
    # restantes sont des coquilles qui n'affichent que les défauts du schéma —
    # cf. `Plant::Knowledge#assessed?`, qui applique la même règle fiche à fiche.
    ASSESSED_SQL = "audited_at IS NOT NULL OR height_max_cm IS NOT NULL OR " \
                   "spread_max_cm IS NOT NULL OR (hardiness IS NOT NULL AND hardiness <> '')".freeze

    scope :documented, -> { where(ASSESSED_SQL) }
    scope :undocumented, -> { where.not(ASSESSED_SQL) }

    # Recherche instantanée : nom latin, noms communs FR, ou nom commun (annexe).
    # Sous-requête sur les annexes plutôt que LEFT JOIN + DISTINCT : PostgreSQL
    # refuse `SELECT DISTINCT … ORDER BY LOWER(latin_name)` (l'expression d'ordre
    # doit figurer dans le SELECT), et le tableur trie toujours ses résultats.
    scope :matching, ->(q) {
      named = Plant::CommonName.where(target_type: name)
                               .where(*Plant::CommonName.ilike_unaccent("plant_common_names.name", q))
                               .select(:target_id)
      # Chercher « Smoky » ou « Reinette » doit ramener l'espèce : un concepteur
      # connaît souvent le cultivar avant le nom d'espèce, et repartir bredouille
      # d'une recherche qui EXISTE dans la base est le pire des résultats.
      by_variety = Plant::Variety.where(*Plant::Variety.ilike_unaccent(
        [ "plant_varieties.latin_name", "plant_varieties.common_names_fr" ], q
      )).select(:species_id)

      where(*ilike_unaccent([ "plant_species.latin_name", "plant_species.common_names_fr" ], q))
        .or(where(id: named))
        .or(where(id: by_variety))
    }

    def to_param = "#{id}-#{latin_name.parameterize}"
    def display_name = latin_name
    def edible? = edible_rating.present?
    def medicinal? = medicinal_rating.present?

    # Nom commun principal (colonne dénormalisée, sinon 1re annexe FR).
    def primary_common_name
      common_names_fr.presence || common_names_in("fr").first&.name
    end

    # Les catégories de ressources présentes (edible/medicinal/…) d'après resource_parts.
    def resource_categories
      Array(resource_parts).select { |_cat, parts| Array(parts).any? }.keys
    end
  end
end
