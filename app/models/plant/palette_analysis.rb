module Plant
  # Ce qu'une palette dit d'elle-même quand on la lit en concepteur.
  #
  # Une liste d'espèces n'est pas une conception. Ce qui fait la différence tient
  # en trois lectures, et les trois se calculent sur la donnée déjà en base :
  #
  #   - le CALENDRIER : de quoi on récolte chaque mois, et surtout les creux. Sur
  #     la palette d'essai, rien entre décembre et avril — c'est là que commence
  #     la vraie conversation de conception, pas dans la liste des noms.
  #   - les FONCTIONS : une forêt comestible est un système (azote, mellifère,
  #     couvre-sol, matière organique, brise-vent, auxiliaires, minéraux), pas
  #     une collection. Ce qui MANQUE compte autant que ce qui est là.
  #   - l'EMPRISE : 54,2 m² de couronnes adultes pour cinq espèces. Sans surface,
  #     une palette est une liste de courses ; avec, c'est un plan.
  #
  # Les fiches muettes sur un critère ne sont pas comptées comme des zéros : elles
  # sont dénombrées à part (`species_without_spread`, `species_without_harvest`).
  # Additionner l'ignorance à zéro produirait un chiffre faux et rassurant —
  # exactement ce que `Plant::Knowledge` corrige ailleurs.
  class PaletteAnalysis
    # Les fonctions qu'un concepteur cherche à couvrir. L'ordre est celui de la
    # conversation : nourrir le sol, nourrir les insectes, couvrir, abriter.
    KEY_FUNCTIONS = %w[nitrogen organic-matter minerals mellifere beneficial-insects
                       ground-cover windbreak].freeze

    attr_reader :entries

    def initialize(palette)
      @entries = palette.entries.includes(:species, :variety).to_a
    end

    def species = @species ||= entries.map(&:species).uniq

    def empty? = entries.empty?

    # ── Le calendrier ─────────────────────────────────────────────────────────

    # mois canonique => espèces qui récoltent ce mois-là.
    def harvest_calendar
      @harvest_calendar ||= ::Plant::Vocabulary::MONTH_KEYS.index_with do |month|
        species.select { |s| harvest_months_of(s).include?(month) }
      end
    end

    # Les mois sans rien à récolter — le vrai sujet d'une palette.
    def harvest_gaps = harvest_calendar.select { |_month, list| list.empty? }.keys

    def harvest_months_covered = ::Plant::Vocabulary::MONTH_KEYS.size - harvest_gaps.size

    # Celles dont on ignore la récolte : elles ne creusent pas le calendrier, on
    # ne sait simplement pas.
    def species_without_harvest = species.reject { |s| ::Plant::Knowledge.known?(s, "harvest_months") }

    # ── Les fonctions ─────────────────────────────────────────────────────────

    def functions
      @functions ||= KEY_FUNCTIONS.index_with do |function|
        species.select { |s| services_of(s).include?(function) }
      end
    end

    def covered_functions = functions.select { |_key, list| list.any? }.keys

    def missing_functions = functions.select { |_key, list| list.empty? }.keys

    # ── L'emprise au sol ──────────────────────────────────────────────────────

    # Surface des couronnes adultes, en m². Une couronne se lit comme un disque :
    # c'est l'approximation que fait tout concepteur au crayon.
    def footprint_m2
      @footprint_m2 ||= entries.sum do |entry|
        spread = entry.species.spread_max_cm
        next 0.0 if spread.blank?

        Math::PI * (spread / 200.0)**2 * entry.quantity.to_i
      end.round(1)
    end

    def species_without_spread = species.reject { |s| ::Plant::Knowledge.known?(s, "spread") }

    def plant_count = entries.sum { |e| e.quantity.to_i }

    # ── La pollinisation ──────────────────────────────────────────────────────

    # Un cultivar autostérile planté seul ne donnera jamais de fruit, et un pied
    # dioïque seul non plus. C'est l'erreur de conception la plus coûteuse : elle
    # ne se voit qu'au bout de cinq ans.
    def pollination_alerts
      species.filter_map do |sp|
        next if pollinators_for(sp) >= 2

        kind = ::Plant::Vocabulary.canonical(:fertility, sp.fertility)
        { species: sp, kind: kind.tr("-", "_").to_sym } if %w[self-sterile dioecious].include?(kind)
      end
    end

    private

    def entries_of(species) = entries.select { |e| e.species_id == species.id }

    # Combien de partenaires de pollinisation GÉNÉTIQUEMENT distincts la palette
    # prévoit pour cette espèce. Deux cultivars différents en font deux ; trois
    # exemplaires du MÊME cultivar n'en font qu'un — ce sont des clones, ils ne se
    # pollinisent pas. Des semis d'espèce nue, eux, sont tous différents.
    def pollinators_for(species)
      entries_of(species).sum { |entry| entry.variety_id.nil? ? entry.quantity.to_i : 1 }
    end

    def harvest_months_of(species)
      (@harvest_cache ||= {})[species.id] ||=
        Array(species.harvest_months).filter_map { |m| ::Plant::Vocabulary.canonical_month(m) }.uniq
    end

    def services_of(species)
      (@services_cache ||= {})[species.id] ||=
        Array(species.eco_services_provided).filter_map { |v| ::Plant::Vocabulary.canonical(:eco_services_provided, v) }.uniq
    end
  end
end
