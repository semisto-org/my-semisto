module Plant
  # Les colonnes du tableau botanique : ce que le membre choisit de comparer.
  #
  # Un concepteur ne regarde pas les mêmes critères selon ce qu'il dessine — une
  # haie brise-vent appelle la hauteur et le feuillage, un sous-étage appelle
  # l'ombre et la récolte. Le tableau se configure donc, et la configuration vit
  # en BASE : on ouvre la base depuis son bureau puis depuis son portable, et
  # retrouver ses colonnes fait partie de « c'est mon outil ».
  #
  # Chaque colonne dit comment elle se rend, pour que le tableau reste une seule
  # boucle plutôt qu'une cascade de `if`.
  module TableColumns
    # clé => { label (i18n), width, cell (partial ou lambda) }
    ALL = {
      "plant_type"     => { i18n: "my_semisto.database.facets.plant_type" },
      "height"         => { i18n: "my_semisto.database.columns.height" },
      "exposures"      => { i18n: "my_semisto.database.facets.exposures" },
      "soil_moisture"  => { i18n: "my_semisto.database.facets.soil_moisture" },
      "zone"           => { i18n: "my_semisto.database.columns.zone" },
      "edible"         => { i18n: "my_semisto.database.columns.edible" },
      "harvest"        => { i18n: "my_semisto.database.calendar_rows.harvest" },
      "thumbs"         => { i18n: "my_semisto.database.columns.thumbs" },
      # Colonnes optionnelles — celles qu'on ajoute selon le projet en cours.
      "spread"         => { i18n: "my_semisto.database.columns.spread" },
      "foliage_type"   => { i18n: "my_semisto.database.facets.foliage_type" },
      "life_cycle"     => { i18n: "my_semisto.database.facets.life_cycle" },
      "fertility"      => { i18n: "my_semisto.database.facets.fertility" },
      "eco_services"   => { i18n: "my_semisto.database.facets.eco_services" },
      "edible_parts"   => { i18n: "my_semisto.database.facets.edible_parts" },
      "flowering"      => { i18n: "my_semisto.database.calendar_rows.flowering" },
      "growth_rate"    => { i18n: "my_semisto.database.growth_rate" },
      "root_system"    => { i18n: "my_semisto.database.root_system" },
      "soil_richness"  => { i18n: "my_semisto.database.soil_richness" },
      "origin"         => { i18n: "my_semisto.database.origin" },
      "varieties"      => { i18n: "my_semisto.database.varieties" },
      "medicinal"      => { i18n: "my_semisto.database.medicinal_rating" },
      # Ce que la fiche sait d'elle-même : sur un catalogue peuplé par vagues, la
      # question « puis-je m'appuyer sur cette ligne ? » vaut une colonne.
      "knowledge"      => { i18n: "my_semisto.database.columns.knowledge" }
    }.freeze

    # Ce qu'on voit sans rien avoir choisi : la strate, la taille, la lumière, le
    # sol, le froid, ce qui se mange, quand ça se récolte, et l'estime des pairs.
    DEFAULT = %w[plant_type height exposures soil_moisture zone edible harvest thumbs].freeze

    KEYS = ALL.keys.freeze

    def self.label(key) = I18n.t(ALL.dig(key, :i18n), default: key.humanize)

    # Les clés retenues pour un membre, nettoyées de ce qui n'existe plus (une
    # colonne retirée du code ne doit pas casser le tableau de qui l'avait choisie).
    def self.for(member)
      chosen = Array(member&.plant_table_columns) & KEYS
      chosen.presence || DEFAULT
    end

    def self.sanitize(keys) = (Array(keys) & KEYS).presence || DEFAULT
  end
end
