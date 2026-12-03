# Présentation d'une fiche botanique côté portail membre.
#
# Toutes ces méthodes partagent une règle : une donnée absente ne produit RIEN
# (nil ou tableau vide), jamais un tiret ni une ligne vide. Le catalogue est
# inégalement rempli — 62 % des espèces ont une hauteur, 22 % des services
# écosystémiques — et une fiche criblée de tirets donne l'impression d'une base
# pauvre alors qu'elle est simplement honnête sur ce qu'elle sait.
module PlantSheetHelper
  CALENDAR_ROWS = [
    { key: "flowering_months", label_key: "flowering", color: "#c9a227" },
    { key: "fruiting_months",  label_key: "fruiting",  color: "#b0453c" },
    { key: "harvest_months",   label_key: "harvest",   color: "#6d7a00" },
    { key: "pruning_months",   label_key: "pruning",   color: "#5b5781" }
  ].freeze

  # Les colonnes jsonb du catalogue contiennent parfois du TEXTE JSON (héritage des
  # imports legacy) plutôt qu'un tableau. On lit les deux.
  def plant_array(raw)
    case raw
    when Array then raw
    when String
      parsed = JSON.parse(raw) rescue nil
      parsed.is_a?(Array) ? parsed : []
    else []
    end
  end

  # Étiquettes françaises d'une facette, dédupliquées : « leaf » et « Feuilles »
  # présents sur la même fiche ne doivent pas produire deux fois « Feuille ».
  def plant_facet_list(raw, facet)
    plant_array(raw)
      .filter_map { |v| Plant::Vocabulary.canonical(facet, v) }
      .uniq
      .map { |key| Plant::Vocabulary.label(facet, key) }
  end

  def plant_facet_labels(raw, facet) = plant_facet_list(raw, facet).join(", ").presence

  # Valeurs sans vocabulaire canonique (transformations, types de sol) : on traduit
  # ce qu'on connaît et on laisse passer le reste tel quel plutôt que de le perdre.
  def plant_raw_list(raw, i18n_scope)
    plant_array(raw).map { |v| t("plant.vocabulary.#{i18n_scope}.#{v}", default: v.to_s.humanize) }.uniq
  end

  # « 1 – 5 m » plutôt que « 100 – 500 cm » : un concepteur pense en mètres dès
  # qu'on dépasse le couvre-sol.
  def plant_height_label(species)
    plant_range_label(species.height_min_cm, species.height_max_cm)
  end

  def plant_dimensions_label(species)
    height = plant_range_label(species.height_min_cm, species.height_max_cm)
    spread = plant_range_label(species.spread_min_cm, species.spread_max_cm)
    return species.height_description.presence if height.nil? && spread.nil?

    [ height && "H #{height}", spread && "⌀ #{spread}" ].compact.join(" · ").presence
  end

  def plant_range_label(min, max)
    return nil if min.blank? && max.blank?
    return plant_length(min || max) if min.blank? || max.blank? || min == max

    "#{plant_length(min)} – #{plant_length(max)}"
  end

  def plant_length(cm)
    cm >= 100 ? "#{(cm / 100.0).round(1).to_s.sub(/\.0\z/, '')} m" : "#{cm} cm"
  end

  # « Zone 5 (−29 °C) » : la zone seule ne parle qu'aux initiés, la température
  # seule ne se compare pas. On donne les deux quand la fiche annonce une zone.
  def plant_hardiness_label(species)
    raw = species.hardiness.to_s
    return nil if raw.blank?

    zone = Plant::Vocabulary.canonical_zone(raw)
    return raw if zone.nil?

    t("my_semisto.database.zone_with_temp", zone: zone, temp: plant_zone_min_temperature(zone))
  end

  # Borne basse de la zone USDA (zone 2 démarre à −45,6 °C, pas de 5,6 °C).
  def plant_zone_min_temperature(zone) = (-45.6 + (zone - 2) * 5.6).round

  # « Juil → Sep » quand les mois se suivent, « Juin · Sep · Oct » quand ils
  # sautent. Un concepteur lit une SAISON, pas une collection de cases : c'est la
  # continuité qui l'intéresse, et la rupture quand il y en a une.
  def plant_month_span(month_keys)
    order = Plant::Vocabulary::MONTH_KEYS
    sorted = month_keys.sort_by { |m| order.index(m) }
    return "" if sorted.empty?

    runs = sorted.slice_when { |a, b| order.index(b) != order.index(a) + 1 }.to_a
    runs.map { |run|
      first = plant_month_short(run.first)
      run.size > 1 ? "#{first} → #{plant_month_short(run.last)}" : first
    }.join(" · ")
  end

  def plant_month_short(key) = Plant::Vocabulary.month_short(key)

  def plant_has_calendar?(species) = plant_calendar_rows(species).any?

  def plant_calendar_rows(species)
    CALENDAR_ROWS.filter_map do |row|
      months = plant_array(species.public_send(row[:key]))
                 .filter_map { |m| Plant::Vocabulary.canonical_month(m) }.uniq
      next if months.empty?

      { label: t("my_semisto.database.calendar_rows.#{row[:label_key]}"), months: months, color: row[:color] }
    end
  end

  def plant_has_uses?(species)
    species.edible_rating.present? || species.medicinal_rating.present? ||
      plant_array(species.edible_parts).any? || plant_array(species.transformations).any? ||
      plant_array(species.eco_services_provided).any?
  end

  # Ce qui doit être vu AVANT de mettre la plante dans une palette. Le drageonnage
  # et le caractère invasif ne sont pas des défauts en soi — ils se plantent
  # simplement en connaissance de cause.
  # `short:` — dans une liste (registre, palette), on nomme le risque ; le détail
  # toxicologique, qui fait trois lignes, appartient à la fiche.
  def plant_warnings(species, short: false)
    warnings = []
    warnings << t("my_semisto.database.warnings.invasive") if species.is_invasive?
    warnings << t("my_semisto.database.warnings.suckering") if species.is_drageonnant?
    if species.toxic_elements.present?
      warnings << (short ? t("my_semisto.database.warnings.toxic_short")
                         : t("my_semisto.database.warnings.toxic", detail: truncate(species.toxic_elements.to_s, length: 160)))
    end
    fertility = Plant::Vocabulary.canonical(:fertility, species.fertility)
    warnings << t("my_semisto.database.warnings.self_sterile") if fertility == "self-sterile"
    warnings << t("my_semisto.database.warnings.dioecious") if fertility == "dioecious"
    warnings
  end

  # ── Savoir et ignorance ──────────────────────────────────────────────────────

  def plant_knows?(record, field) = Plant::Knowledge.known?(record, field)

  # La marque d'un critère non renseigné, dans le registre. Un blanc laisserait
  # croire à un oubli d'affichage ; « — » dit qu'on a regardé.
  def plant_unknown
    tag.span("–", class: "my-sheet-unknown", title: t("my_semisto.database.not_documented"))
  end

  def plant_completeness(species) = Plant::Knowledge.completeness(species)

  # Les fiches se rangent en trois états lisibles plutôt qu'en pourcentage brut :
  # ce qu'un concepteur veut savoir, c'est s'il peut s'appuyer dessus.
  def plant_completeness_tone(level)
    case level
    when :documented   then "border-[#6d7a00]/30 bg-[#6d7a00]/8 text-[#4b5400]"
    when :partial      then "border-amber-200 bg-amber-50 text-amber-900"
    else "border-loam-200 bg-loam-50 text-loam-500"
    end
  end

  # Les sources qu'un concepteur ouvre en premier passent devant : PFAF pour les
  # usages comestibles, Kew et GBIF pour la taxonomie et la répartition, l'article
  # encyclopédique ensuite, le reste après.
  # Le `reference_type` importé est souvent générique (« website », « database ») :
  # s'y fier seul reléguait PFAF — la source qu'un concepteur ouvre en premier pour
  # une comestibilité — derrière trois Wikipédia. On lit donc le type, la source ET
  # le titre, et le premier motif qui parle décide.
  REFERENCE_ORDER = [
    [ "pfaf", /pfaf|plants for a future/i ],
    [ "kew", /kew|powo/i ],
    [ "gbif", /gbif/i ],
    [ "tela", /tela.?botanica/i ],
    [ "wikipedia", /wikip[ée]d/i ],
    [ "wikimedia", /wikimedia|commons/i ]
  ].freeze

  # Le titre débarrassé de la source qu'il répète — les imports ont produit des
  # « Amelanchier alnifolia — Wikipédia (FR) » avec la source à côté.
  def plant_reference_title(reference)
    title = reference.title.to_s.strip
    source = reference.source.to_s.strip
    return title if source.blank?

    cleaned = title.sub(/\s*[\u2014–-]\s*#{Regexp.escape(source)}\s*\z/i, "").strip
    cleaned.presence || title
  end

  def plant_reference_source_shown?(reference)
    source = reference.source.to_s.strip
    source.present? && !plant_reference_title(reference).downcase.include?(source.downcase)
  end

  def plant_reference_rank(reference)
    haystack = "#{reference.reference_type} #{reference.source} #{reference.title}"
    index = REFERENCE_ORDER.index { |_key, pattern| haystack.match?(pattern) }
    index || REFERENCE_ORDER.size
  end

  # Le résumé d'une variété : sa description si elle en a une, sinon ses notes.
  # Court par construction — dans une liste de cultivars, deux lignes suffisent à
  # dire ce qui les distingue ; la fiche complète dira le reste.
  def plant_variety_summary(variety, length: 150)
    text = variety.description.presence || variety.additional_notes.presence
    return nil if text.blank?

    truncate(text.to_s.squish, length: length, separator: " ")
  end

  # Variété : mêmes règles, champs propres au cultivar.
  def plant_variety_stats(variety)
    {
      taste: variety.taste_rating,
      maturity: variety.maturity.presence,
      fruit_size: variety.fruit_size.presence,
      storage_life: variety.storage_life.presence,
      productivity: variety.productivity.presence,
      disease_resistance: variety.disease_resistance.presence,
      juice_quality: variety.juice_quality.presence,
      fertility: variety.fertility.presence
    }.compact
  end
end
