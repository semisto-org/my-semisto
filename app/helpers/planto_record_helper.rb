# Phase 7 — présentation de la FICHE botanique (drill-down genre/espèce/variété).
# Rend lisibles les données riches (souvent hétérogènes : import legacy mêlant
# codes EN/FR et texte libre). Parti pris : ne jamais choquer sur une valeur
# sale — on humanise avec grâce, on masque le vide, on affiche ce qu'on a.
module PlantoRecordHelper
  DASH = "–".freeze

  # ISC-803/804 — rendu d'une proposition Nova : libellé FR du champ visé et
  # valeur lisible (les cm redeviennent des mètres, les listes des libellés).
  def planto_suggestion_field_label(field)
    t("planto.suggestions.fields.#{field}", default: field.to_s.humanize)
  end

  def planto_suggestion_value(suggestion) = planto_criterion_value(suggestion.field, suggestion.value)

  # ISC-1496 — ce qu'une source a livré, en une ligne, dans l'ordre des critères
  # de conception. Hauteur et emprise portent leur flèche : « 9 m · 9 m » ne dit
  # pas lequel est lequel.
  def planto_found_summary(found)
    Plant::Suggestion::FIELDS.filter_map do |field|
      next unless found.key?(field)

      value = planto_criterion_value(field, found[field])
      case field
      when "height_max_cm" then "↕ #{value}"
      when "spread_max_cm" then "↔ #{value}"
      else value
      end
    end.join(" · ")
  end

  # ISC-1496 — une valeur de critère lisible, qu'elle vienne d'une proposition,
  # de la fiche (valeur remplacée par une correction) ou d'une source en direct.
  def planto_criterion_value(field, value)
    return DASH if Plant::Knowledge.empty_value?(value)

    case field.to_s
    when "height_max_cm", "spread_max_cm" then planto_metres(value.to_i)
    # Les facettes à vocabulaire canonique parlent FR via Plant::Vocabulary.
    when "plant_type", "soil_moisture", "foliage_type"
      Plant::Vocabulary.label(field.to_sym, value.to_s)
    when "exposures", "eco_services_provided"
      Array(value).map { |v| Plant::Vocabulary.label(field.to_sym, v) }.join(", ")
    when "harvest_months"
      Array(value).map { |v| planto_month_label(v) }.join(", ")
    # Les parties comestibles parlent le vocabulaire `plant_parts` — c'est là que
    # vivent leurs libellés FR, et c'est ce que la fiche affiche déjà à côté.
    when "edible_parts"
      Array(value).map { |v| planto_value_label("plant_parts", v) }.join(", ")
    when "life_cycle", "fertility"
      Array(value).map { |v| planto_value_label(field.to_s, v) }.join(", ")
    when "hardiness" then (z = Plant::Vocabulary.canonical_zone(value)) ? I18n.t("planto.documentation.zone", zone: z) : value.to_s
    else value.to_s
    end
  end

  def planto_month_label(key)
    idx = Plant::Vocabulary::MONTH_KEYS.index(key.to_s)
    idx ? I18n.t("date.month_names")[idx + 1] : key.to_s
  end

  def planto_metres(cm)
    m = cm / 100.0
    "#{(m % 1).zero? ? m.to_i : m} m"
  end

  # Mois → index (1-12). On reconnaît les abréviations EN, les noms FR complets et
  # les abréviations FR ; le reste (saisons « automne »…) tombe en chips à part.
  MONTHS = {
    "jan" => 1, "feb" => 2, "mar" => 3, "apr" => 4, "may" => 5, "jun" => 6,
    "jul" => 7, "aug" => 8, "sep" => 9, "oct" => 10, "nov" => 11, "dec" => 12,
    "janvier" => 1, "février" => 2, "fevrier" => 2, "mars" => 3, "avril" => 4,
    "mai" => 5, "juin" => 6, "juillet" => 7, "août" => 8, "aout" => 8,
    "septembre" => 9, "octobre" => 10, "novembre" => 11, "décembre" => 12, "decembre" => 12
  }.freeze
  MONTH_INITIALS = %w[J F M A M J J A S O N D].freeze

  # Décode une valeur jsonb qui peut arriver en String encodée (cas import) ou
  # déjà en Array/Hash. Renvoie toujours un Array propre de tokens non vides.
  def planto_list(value)
    value = JSON.parse(value) rescue value if value.is_a?(String) && value.strip.start_with?("[", "{")
    Array(value).flatten.map { |v| v.to_s.strip }.reject(&:blank?)
  end

  # Une donnée nommée : label discret + valeur. Rien si la valeur est vide.
  def planto_datum(label, value = nil, &block)
    body = block ? capture(&block) : value
    return if body.blank?
    tag.div(class: "min-w-0") do
      safe_join([
        tag.dt(label, class: "text-xs font-semibold uppercase tracking-[0.08em] text-loam-400"),
        tag.dd(body, class: "mt-0.5 text-[15px] leading-snug text-loam-800")
      ])
    end
  end

  # Chips FR à partir d'un jsonb array. `scope` tente un libellé i18n connu.
  def planto_chips(value, scope: nil, tone: :loam)
    tokens = planto_list(value)
    return if tokens.empty?
    palette = {
      loam:    "bg-loam-100 text-loam-700",
      feuille: "bg-feuille-50 text-feuille-700 ring-1 ring-inset ring-feuille-600/15",
      humus:   "bg-humus-50 text-humus-700 ring-1 ring-inset ring-humus-500/15",
      lichen:  "bg-lichen-100 text-lichen-700"
    }
    tag.div(class: "flex flex-wrap gap-1.5") do
      safe_join(tokens.map { |t|
        tag.span(planto_token_label(scope, t), class: "rounded-full px-2.5 py-0.5 text-[13px] #{palette[tone]}")
      })
    end
  end

  # Libellé FR d'un token : i18n de scope si connu, sinon humanisation douce
  # (tiret/underscore → espace, 1re lettre capitale) — sans écraser un texte FR.
  def planto_token_label(scope, token)
    if scope
      label = t("planto.values.#{scope}.#{token}", default: "")
      return label if label.present?
    end
    return token if token.match?(/[ éèêàçA-ZÀ-Ÿ]/) && token.length > 3 # déjà du texte FR
    token.tr("-_", "  ").strip.capitalize
  end

  # Bande calendrier 12 mois : les mois actifs sont pleins. Les tokens non
  # reconnus (saisons) sont rendus en chips sous la bande.
  def planto_month_strip(value, tone: "bg-humus-400")
    tokens = planto_list(value)
    return if tokens.empty?
    active = tokens.filter_map { |t| MONTHS[t.downcase] }.to_set
    extras = tokens.reject { |t| MONTHS.key?(t.downcase) }
    strip = tag.div(class: "flex gap-1", role: "img", "aria-label": planto_active_months_label(active)) do
      safe_join((1..12).map { |m|
        on = active.include?(m)
        tag.span(MONTH_INITIALS[m - 1],
          class: "flex h-6 w-6 items-center justify-center rounded text-glyph font-semibold #{on ? "#{tone} text-white" : "bg-loam-100 text-loam-300"}")
      })
    end
    extra_chips = extras.any? ? tag.div(planto_chips(extras), class: "mt-1.5") : "".html_safe
    safe_join([ strip, extra_chips ])
  end

  def planto_active_months_label(active)
    return t("planto.fiche.no_month") if active.empty?
    active.to_a.sort.map { |m| I18n.t("date.month_names")[m] }.join(", ")
  end

  # Note (comestibilité / médicinal / goût) en gros, pour l'en-tête de fiche.
  def planto_big_rating(n, label:, color: "bg-humus-400")
    n = n.to_i
    return if n.zero?
    tag.div(class: "inline-flex items-center gap-2") do
      dots = tag.span(class: "inline-flex items-center gap-1") do
        safe_join(1.upto(5).map { |i|
          tag.span("", class: "inline-block h-2.5 w-2.5 rounded-full #{i <= n ? color : 'bg-loam-200'}")
        })
      end
      safe_join([ dots, tag.span(label, class: "text-[13px] font-medium text-loam-500") ])
    end
  end

  # Dimension min–max en cm, basculée en mètres dès qu'on dépasse le mètre (un
  # arbre se lit « 2–12 m », pas « 200–1200 cm »). Sinon la description libre.
  def planto_dimension(min, max, desc)
    lo, hi = [ min, max ].map { |v| v.present? ? v.to_i : nil }
    return desc.presence unless lo || hi
    to_metric = ->(cm) { cm >= 100 ? [ (cm / 100.0).round(1), "m" ] : [ cm, "cm" ] }
    if lo && hi && lo != hi
      lv, _ = to_metric.(lo)
      hv, unit = to_metric.(hi)
      "#{format_dim(lv)}–#{format_dim(hv)} #{unit}"
    else
      v, unit = to_metric.(hi || lo)
      "#{format_dim(v)} #{unit}"
    end
  end

  def format_dim(n)
    n == n.to_i ? n.to_i.to_s : n.to_s.tr(".", ",")
  end

  # Un badge d'en-tête (type, strate…) — pastille claire à filet.
  def planto_badge(text, icon: nil)
    return if text.blank?
    tag.span(class: "inline-flex items-center gap-1.5 rounded-full border border-loam-200/80 bg-white px-3 py-1 text-[13px] font-medium text-loam-600") do
      safe_join([ (icon ? dash_icon(icon, size: 13, css: "text-feuille-500") : "".html_safe), text ])
    end
  end

  # Regroupe resource_parts {cat => [parts]} en libellés FR lisibles.
  def planto_resources(record)
    parts = record.resource_parts
    parts = JSON.parse(parts) rescue {} if parts.is_a?(String)
    return {} unless parts.is_a?(Hash)
    parts.select { |_cat, list| Array(list).any? }
  end
end
