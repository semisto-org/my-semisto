module Plant
  # Le catalogue a été peuplé par vagues (imports legacy, saisies à la main, IA) et
  # ses colonnes à vocabulaire sont hétérogènes : `sun` côtoie `S` et « Ombre légère »,
  # `leaf` côtoie « Feuilles » et « Jeunes feuilles », un mois de récolte peut être
  # `sep`, `Sep`, `september`, « Août », `9` ou `"9"`. Filtrer sur la valeur brute
  # donnerait des résultats faux — et un outil de conception qui ment sur ce qu'il
  # ne montre pas est pire qu'un outil absent.
  #
  # Ce module tient le vocabulaire CANONIQUE : une clé stable par notion, son libellé
  # français, et de quoi retrouver toutes les écritures qui la désignent.
  #
  # Le point important : les variantes utilisées pour requêter ne sont PAS une liste
  # figée dans ce fichier. `variants_in_data` lit les valeurs réellement présentes en
  # base et retient celles qui se canonisent vers la clé demandée. Une nouvelle
  # orthographe apparaît → elle est captée sans toucher au code, tant que sa
  # normalisation retombe sur une clé connue (accents, casse, pluriels et alias
  # explicites sont gérés). Ce qui ne se canonise pas est visible via `unmapped`,
  # qui sert de sonnette d'alarme plutôt que de trou silencieux.
  module Vocabulary
    CACHE_TTL = 10.minutes

    MONTH_KEYS = %w[jan feb mar apr may jun jul aug sep oct nov dec].freeze

    # facette => { colonne, multi (jsonb tableau ?), valeurs canoniques => alias }
    # Les alias listés sont ceux qui ne se déduisent PAS de la normalisation simple
    # (une valeur française, un code court, un synonyme anglais).
    FACETS = {
      plant_type: {
        column: "plant_type", multi: false,
        values: {
          "tree"         => %w[arbre arbres],
          "shrub"        => %w[arbuste arbustes],
          "small-shrub"  => %w[arbrisseau arbrisseaux petit-arbuste smallshrub],
          "herbaceous"   => %w[herbacee herbacees herbace],
          "climber"      => %w[grimpante grimpant liane vine],
          "ground-cover" => %w[couvre-sol couvresol groundcover tapissant],
          "aquatic"      => [ "plante aquatique", "plante aquatique ?", "aquatique" ]
        }
      },
      exposures: {
        column: "exposures", multi: true,
        values: {
          "sun"           => %w[s soleil plein-soleil full-sun pleinsoleil],
          "partial-shade" => [ "mo", "mi-ombre", "miombre", "ombre legere", "light-shade", "partialshade" ],
          "shade"         => %w[o ombre]
        }
      },
      soil_moisture: {
        column: "soil_moisture", multi: false,
        values: {
          "dry"         => [ "sec", "seche", "pas trop sec a frais", "bien draine" ],
          "moist"       => [ "frais", "frais a humide", "humide", "fraiche" ],
          "wet"         => %w[mouille tres-humide],
          "waterlogged" => %w[detrempe gorge-d-eau]
        }
      },
      foliage_type: {
        column: "foliage_type", multi: false,
        values: {
          "deciduous"      => %w[caduc caduque],
          "evergreen"      => %w[persistant persistante],
          "semi-evergreen" => %w[semi-persistant semipersistant],
          "marcescent"     => %w[marcescente]
        }
      },
      life_cycle: {
        column: "life_cycle", multi: false,
        values: {
          "perennial" => %w[vivace vivaces perenne],
          "annual"    => %w[annuel annuelle],
          "biennial"  => %w[bisannuel bisannuelle biennale]
        }
      },
      fertility: {
        column: "fertility", multi: false,
        values: {
          "self-fertile"           => [ "autofertile", "auto-fertile" ],
          "partially-self-fertile" => [ "partiellement autofertile", "partiellement-autofertile" ],
          "self-sterile"           => [ "autosterile", "auto-sterile", "cross-pollination", "pollinisation croisee" ],
          "dioecious"              => %w[dioique dioique]
        }
      },
      edible_parts: {
        column: "edible_parts", multi: true,
        values: {
          "fruit"      => %w[fruits],
          "leaf"       => [ "feuille", "feuilles", "jeunes feuilles" ],
          "flower"     => [ "fleur", "fleurs", "capitules", "chatons" ],
          "seed"       => [ "graine", "graines", "grain", "graines germees" ],
          "root"       => [ "racine", "racines", "tubercule", "tubercules", "rhizomes", "bulb", "bulbe" ],
          "shoot"      => [ "pousse", "pousses", "jeunes pousses", "stem", "tige", "tiges", "pedoncules" ],
          "sap"        => %w[seve],
          "bark"       => [ "ecorce", "ecorce interne", "inner-bark", "innerbark" ]
        }
      },
      eco_services_provided: {
        column: "eco_services_provided", multi: true,
        values: {
          "mellifere"          => %w[melliflore nectarifere pollinator-support],
          "nitrogen"           => [ "fixateur d azote", "nitrogen-fixer", "azote" ],
          "windbreak"          => [ "brise-vent", "brisevent", "hedge", "haie" ],
          "ground-cover"       => %w[couvre-sol weed-suppression],
          "beneficial-insects" => [ "auxiliaires", "insectes auxiliaires" ],
          "birds"              => [ "oiseaux", "bird-habitat", "wildlife-habitat", "wildlife habitat" ],
          "organic-matter"     => [ "biomasse", "matiere organique", "dynamic accumulator" ],
          "erosion-control"    => [ "anti-erosion", "erosion" ],
          "minerals"           => [ "mineraux", "accumulateur", "dynamic accumulator" ],
          "light-shade"        => [ "ombre legere", "ombrage", "shade-provider" ],
          "pioneer"            => [ "pioneer species", "espece pionniere", "pionnier" ],
          "cross-pollination"  => [ "pollinisateur", "pollinisation croisee" ],
          "ornamental"         => %w[ornemental decoratif]
        }
      }
    }.freeze

    # --- Normalisation ------------------------------------------------------

    # Réduit une écriture quelconque à sa forme comparable : sans accent, sans
    # ponctuation de liaison, minuscule. « Ombre légère » → "ombre legere".
    def self.normalize(raw)
      return nil if raw.nil?
      raw.to_s
         .unicode_normalize(:nfd).gsub(/\p{Mn}/, "")
         .downcase.strip
         # Tiret, underscore et espace disent la même chose selon la vague d'import :
         # `erosion-control`, `erosion_control` et « erosion control » sont un seul mot.
         .gsub(/[-_\s]+/, " ")
         .squeeze(" ")
    end

    # Clé canonique d'une valeur brute pour une facette, ou nil si inconnue.
    def self.canonical(facet, raw)
      spec = FACETS.fetch(facet)
      norm = normalize(raw)
      return nil if norm.blank?

      spec[:values].each do |key, aliases|
        return key if normalize(key) == norm
        return key if aliases.any? { |a| normalize(a) == norm }
        # Tolère le singulier/pluriel simple sans multiplier les alias.
        return key if normalize(key) == norm.sub(/s\z/, "") || aliases.any? { |a| normalize(a) == norm.sub(/s\z/, "") }
      end
      nil
    end

    def self.keys(facet) = FACETS.fetch(facet)[:values].keys

    def self.label(facet, key) = I18n.t("plant.vocabulary.#{facet}.#{key}", default: key.to_s)

    def self.options(facet) = keys(facet).map { |k| [ k, label(facet, k) ] }

    def self.multi?(facet) = FACETS.fetch(facet)[:multi]

    def self.column(facet) = FACETS.fetch(facet)[:column]

    # --- Variantes réellement présentes en base ------------------------------

    # Toutes les écritures distinctes trouvées dans la colonne de la facette.
    # Pour une colonne jsonb tableau, on aplatit les éléments.
    #
    # Une liste VIDE n'est jamais mise en cache : un catalogue sans aucune valeur
    # pour une facette est le signe d'une anomalie (colonnes doublement encodées,
    # import en cours), pas une réponse à mémoriser dix minutes. Ce piège a coûté
    # une vérification en production — les données étaient réparées, le cache
    # continuait de répondre « rien ».
    def self.values_in_data(facet)
      cached = Rails.cache.read("plant/vocabulary/#{facet}/values")
      return cached if cached.present?

      values = read_values(facet)
      Rails.cache.write("plant/vocabulary/#{facet}/values", values, expires_in: CACHE_TTL) if values.any?
      values
    end

    # Les écritures distinctes d'une colonne jsonb de `plant_species`.
    #
    # Le nom de colonne ne peut pas être lié en paramètre — PostgreSQL n'accepte
    # un `$1` que pour une VALEUR, jamais pour un identifiant. On le fait donc
    # passer par deux gardes plutôt qu'une : il doit appartenir aux colonnes
    # RÉELLES de la table, puis il est cité par l'adaptateur. La première refuse
    # tout ce qui n'est pas une vraie colonne ; la seconde met le nom hors
    # d'atteinte de la syntaxe.
    #
    # Aucun appelant ne passe aujourd'hui autre chose qu'une constante
    # (`FACETS[…][:column]`, ou le littéral `"harvest_months"`). C'était déjà
    # sûr — mais sûr par la grâce des appelants, ce qui ne se relit pas et ne
    # survit pas au premier appelant suivant.
    def self.jsonb_values_sql(column)
      name = column.to_s
      raise ArgumentError, "colonne inconnue : #{name}" unless ::Plant::Species.column_names.include?(name)

      cite = ::Plant::Species.connection.quote_column_name(name)
      "SELECT DISTINCT jsonb_array_elements_text(#{cite}) AS v FROM plant_species " \
        "WHERE jsonb_typeof(#{cite}) = 'array'"
    end

    def self.read_values(facet)
      spec = FACETS.fetch(facet)
      col = spec[:column]
      if spec[:multi]
        ::Plant::Species.connection.select_values(jsonb_values_sql(col))
      else
        ::Plant::Species.where.not(col => [ nil, "" ]).distinct.pluck(col)
      end
    end

    # Les écritures brutes à interroger pour une clé canonique donnée.
    def self.variants_in_data(facet, key)
      values_in_data(facet).select { |raw| canonical(facet, raw) == key }
    end

    # Écritures présentes en base qu'aucune clé ne réclame — le signal qu'une
    # notion nouvelle est apparue (ou qu'une saisie est à nettoyer).
    def self.unmapped(facet)
      values_in_data(facet).reject { |raw| canonical(facet, raw) }
    end

    # --- Mois ---------------------------------------------------------------

    MONTH_ALIASES = {
      "jan" => %w[janvier january], "feb" => %w[fev fevrier february],
      "mar" => %w[mars march],      "apr" => %w[avr avril april],
      "may" => %w[mai],             "jun" => %w[juin june],
      "jul" => %w[juil juillet july], "aug" => %w[aout august],
      "sep" => %w[sept septembre september], "oct" => %w[octobre october],
      "nov" => %w[novembre november], "dec" => %w[déc decembre december]
    }.freeze

    # `sep`, "Sep", "september", « Septembre », 9 et "9" désignent le même mois.
    def self.canonical_month(raw)
      norm = normalize(raw)
      return nil if norm.blank?
      if norm.match?(/\A\d{1,2}\z/)
        n = norm.to_i
        return MONTH_KEYS[n - 1] if n.between?(1, 12)
        return nil
      end
      MONTH_KEYS.find { |k| k == norm } ||
        MONTH_ALIASES.find { |k, aliases| aliases.any? { |a| normalize(a) == norm } }&.first ||
        MONTH_KEYS.find { |k| norm.start_with?(k) }
    end

    def self.month_label(key) = I18n.t("plant.vocabulary.months.#{key}", default: key.to_s)

    def self.month_short(key) = I18n.t("plant.vocabulary.months_short.#{key}", default: month_label(key))

    # Le filtre affiche les abréviations : douze cases doivent tenir sur une ligne
    # et se lire comme un calendrier, pas comme une liste.
    def self.month_options = MONTH_KEYS.map { |k| [ k, month_short(k) ] }

    # Écritures de mois présentes dans une colonne jsonb donnée pour un mois canonique.
    def self.month_variants_in_data(column, key)
      cache_key = "plant/vocabulary/months/#{column}"
      values = Rails.cache.read(cache_key)
      if values.blank?
        values = ::Plant::Species.connection.select_values(jsonb_values_sql(column))
        Rails.cache.write(cache_key, values, expires_in: CACHE_TTL) if values.any?
      end
      values.select { |raw| canonical_month(raw) == key }
    end

    # --- Rusticité ----------------------------------------------------------

    # La colonne mélange « zone-5 » et des températures (« -15°C », « -25/-30°C (USDA 4) »).
    # Les deux disent la même chose : la zone USDA est une plage de minimum absolu de
    # 5,6 °C de large, à partir de -45,6 °C pour la zone 2.
    def self.canonical_zone(raw)
      norm = normalize(raw)
      return nil if norm.blank?
      if (m = norm.match(/zone[\s-]*(\d{1,2})/))
        z = m[1].to_i
        return z if z.between?(1, 13)
        return nil
      end
      # Température : on prend la plus BASSE annoncée (« -16°C à -18°C » → -18).
      # `normalize` écrase le tiret (il vaut espace ailleurs) alors qu'ici il PORTE
      # le sens — on relit donc la valeur brute, juste dépouillée de ses accents.
      raw_temp = raw.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase
      time = raw_temp.scan(/-\s*(\d{1,2})\s*°?\s*c/).flatten.map { |d| -d.to_i }
      return nil if time.empty?
      zone_for_temperature(time.min)
    end

    # Zone USDA d'un minimum absolu en °C (zone 2 démarre à -45,6 °C, pas de 5,6 °C).
    def self.zone_for_temperature(celsius)
      zone = 2 + ((celsius - (-45.6)) / 5.6).floor
      zone.clamp(1, 13)
    end

    # Écritures dont la zone est AU PLUS `zone` — donc au moins aussi rustiques.
    def self.hardiness_variants_up_to(zone)
      values = Rails.cache.read("plant/vocabulary/hardiness/values")
      if values.blank?
        values = ::Plant::Species.where.not(hardiness: [ nil, "" ]).distinct.pluck(:hardiness)
        Rails.cache.write("plant/vocabulary/hardiness/values", values, expires_in: CACHE_TTL) if values.any?
      end
      values.select { |raw| (z = canonical_zone(raw)) && z <= zone }
    end
  end
end
