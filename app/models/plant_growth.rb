# 7b.4-V1.x T5 (ISC-523, PRD §8) — d'où viennent les deux données de croissance,
# et avec quelle CONFIANCE. C'est la question qui compte : un jardin simulé sur
# des valeurs par défaut n'est pas un jardin simulé sur des mesures, et l'écran
# doit pouvoir le dire (« modèle indicatif »).
#
# Cascade, du plus précis au plus général :
#   1. la variété (un cultivar nain mûrit plus vite que son espèce)
#   2. l'espèce
#   3. la vitesse de croissance de l'espèce, si elle est renseignée
#   4. le défaut de la strate — toujours signalé comme tel
module PlantGrowth
  module_function

  # Défauts agronomiques par strate canonique Conceptio (années). Grossiers et
  # assumés : ils servent à ne pas bloquer une simulation, pas à faire autorité.
  MATURITY_BY_STRATA = {
    "canopy" => 25, "sub_canopy" => 12, "shrub" => 5, "herbaceous" => 2,
    "ground_cover" => 2, "vine" => 4, "root" => 2, "aquatic" => 3
  }.freeze

  PRODUCTION_BY_STRATA = {
    "canopy" => 8, "sub_canopy" => 5, "shrub" => 3, "herbaceous" => 2,
    "ground_cover" => 2, "vine" => 3, "root" => 2, "aquatic" => 2
  }.freeze

  # `growth_rate` de Planto est une chaîne libre saisie en deux langues
  # (« Rapide », "fast", "slow-start", « Lente »…). On la normalise plutôt que
  # de l'ignorer : c'est la seule information de vitesse sur 1113 espèces.
  FAST = /rapid|fast/i
  SLOW = /lent|slow/i

  Resolution = Struct.new(:years, :source, keyword_init: true) do
    # Une valeur par défaut ou dérivée n'est PAS une mesure : l'écran le dit.
    def indicative? = source != :variety && source != :species
  end

  def maturity(strata:, species: nil, variety: nil)
    resolve(strata: strata, species: species, variety: variety,
            attribute: :maturity_years, defaults: MATURITY_BY_STRATA)
  end

  def production_start(strata:, species: nil, variety: nil)
    resolve(strata: strata, species: species, variety: variety,
            attribute: :production_start_year, defaults: PRODUCTION_BY_STRATA)
  end

  # Largeur adulte (m) : la moyenne min/max de Planto, à défaut le max, à défaut
  # un défaut de strate. En mètres parce que le canvas est en mètres.
  SPREAD_BY_STRATA = {
    "canopy" => 8.0, "sub_canopy" => 4.0, "shrub" => 1.5, "herbaceous" => 0.6,
    "ground_cover" => 0.3, "vine" => 1.0, "root" => 0.4, "aquatic" => 0.8
  }.freeze

  # Hauteur adulte (m) — même cascade que l'envergure. Les défauts sont grossiers
  # et assumés : sans eux, la coupe de strates n'afficherait que les espèces
  # mesurées (677 sur 1113 au catalogue) et dirait moins que le jardin réel.
  HEIGHT_BY_STRATA = {
    "canopy" => 12.0, "sub_canopy" => 6.0, "shrub" => 2.5, "herbaceous" => 0.8,
    "ground_cover" => 0.2, "vine" => 4.0, "root" => 0.5, "aquatic" => 1.0
  }.freeze

  def adult_height_m(strata:, species: nil)
    min = species&.height_min_cm
    max = species&.height_max_cm
    return ((min + max) / 2.0) / 100.0 if min && max
    return max / 100.0 if max
    return min / 100.0 if min
    HEIGHT_BY_STRATA.fetch(strata.to_s, 2.0)
  end

  # #1324 — L'ENVERGURE ADULTE, ET D'OÙ ELLE VIENT. Le houppier attendu d'un
  # plant se PROPOSE dans le panneau (« ex. 6 m — moyenne de l'espèce ») ; une
  # proposition qui ne dit pas sa provenance est une affirmation déguisée, et
  # c'est exactement ce que la décision du 2026-08-12 refuse. La cascade est
  # celle de `adult_spread_m`, inchangée — seule la source est désormais dite.
  Spread = Struct.new(:metres, :source, keyword_init: true) do
    def indicative? = source != :species
  end

  def spread(strata:, species: nil)
    min = species&.spread_min_cm
    max = species&.spread_max_cm
    return Spread.new(metres: ((min + max) / 2.0) / 100.0, source: :species) if min && max
    return Spread.new(metres: max / 100.0, source: :species) if max
    return Spread.new(metres: min / 100.0, source: :species) if min
    Spread.new(metres: SPREAD_BY_STRATA.fetch(strata.to_s, 1.0), source: :strata_default)
  end

  def adult_spread_m(strata:, species: nil) = spread(strata: strata, species: species).metres

  # LA VUE TEMPORELLE NE S'OUVRE QUE SI QUELQU'UN A MESURÉ QUELQUE CHOSE.
  #
  # Décision de Michael du 2026-08-12 (fiche de décisions, réponse 14) : « retire
  # la vue tant qu'il n'y a pas de données ». Au moment où il l'a prise, ZÉRO des
  # 1113 espèces et ZÉRO des 766 variétés du catalogue portaient leur délai de
  # maturité ou leur année d'entrée en production. La vue Temporelle tournait donc
  # entièrement sur les défauts de strate ci-dessus : « couvert 17 % → 77 % en 15
  # ans » était une courbe juste calculée sur des nombres que personne n'avait
  # relevés. Un outil de conception qui affirme un avenir inventé abîme la
  # confiance qu'on met dans tout le reste.
  #
  # La porte est posée sur la DONNÉE, pas dans un réglage : dès qu'une espèce ou
  # une variété du jardin porte une de ses deux valeurs, l'onglet réapparaît de
  # lui-même. Rien à rallumer, rien à se rappeler.
  def measured?(items)
    Array(items).any? { |item| measured_item?(item) }
  end

  def measured_item?(item)
    species = item.species
    return false if species.nil? && item.variety.nil?
    args = { strata: item.strata, species: species, variety: item.variety }
    !maturity(**args).indicative? || !production_start(**args).indicative?
  end

  def resolve(strata:, species:, variety:, attribute:, defaults:)
    from_variety = variety&.public_send(attribute)
    return Resolution.new(years: from_variety, source: :variety) if from_variety.to_i.positive?

    from_species = species&.public_send(attribute)
    return Resolution.new(years: from_species, source: :species) if from_species.to_i.positive?

    base = defaults.fetch(strata.to_s, 5)
    rate = species&.growth_rate.to_s
    return Resolution.new(years: [ (base * 0.7).round, 1 ].max, source: :growth_rate) if rate.match?(FAST)
    return Resolution.new(years: (base * 1.3).round, source: :growth_rate) if rate.match?(SLOW)

    Resolution.new(years: base, source: :strata_default)
  end
  private_class_method :resolve
end
