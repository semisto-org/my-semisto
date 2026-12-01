namespace :planto do
  # 7b.4-V1.x T5 (ISC-523) — la question qui décide si la vue temporelle dit
  # quelque chose : combien d'espèces RÉELLEMENT utilisées dans les palettes
  # portent leurs deux données de croissance ? Le reste tourne sur des défauts
  # de strate, et l'écran doit le dire.
  desc "Couverture des données de croissance (délai de maturité, année de production) sur les espèces réellement utilisées dans les palettes"
  task growth_coverage: :environment do
    items = PaletteItem.where.not(variety_id: nil).includes(variety: :species)
    especes = items.filter_map { |i| i.variety&.species }.uniq

    renseignees = especes.count { |s| s.maturity_years.to_i.positive? }
    production = especes.count { |s| s.production_start_year.to_i.positive? }
    avec_spread = especes.count { |s| s.spread_max_cm.present? || s.spread_min_cm.present? }

    puts "[planto:growth_coverage] espèces utilisées dans les palettes : #{especes.size}"
    puts "  délai de maturité renseigné    : #{renseignees}/#{especes.size}"
    puts "  année de production renseignée : #{production}/#{especes.size}"
    puts "  largeur adulte connue (Planto)  : #{avec_spread}/#{especes.size}"
    puts "  → les autres tournent sur les défauts de strate (PlantGrowth), déclarés indicatifs."

    manquantes = especes.reject { |s| s.maturity_years.to_i.positive? }.first(15)
    puts "  à renseigner en priorité : #{manquantes.map(&:latin_name).join(', ')}" if manquantes.any?
    puts "[planto:growth_coverage] catalogue entier : #{Plant::Species.where.not(maturity_years: nil).count}/#{Plant::Species.count}"
  end
end
