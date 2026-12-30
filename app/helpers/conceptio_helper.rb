# 7b.4-V1 T2/T3 — helpers de rendu du canvas Concept. Le monde SVG fait 1600×900 ;
# toutes les géométries stockées sont normalisées 0..1 (la conversion métrique,
# elle, passe par la calibration du Concept — jamais par ici).
module ConceptioHelper
  # LES ONGLETS DU DESIGN LABS DASHBOARD (2026-10-28, Michael) — même barre que
  # la lentille Academy. « Reporting » (ex-Finances › Design Lab) avant
  # « Stagiaires ».
  CONCEPTIO_TABS = {
    requests: { icon: "inbox", path: :conceptio_requests_path },
    projects: { icon: "folder", path: :conceptio_designs_path },
    reporting: { icon: "bar-chart", path: :conceptio_reporting_path },
    interns: { icon: "users", path: :conceptio_interns_path }
  }.freeze

  WORLD_W = 1600.0
  WORLD_H = 900.0

  # Rail des calques WASPA — clé, n° d'ordre, classe de pastille. Chaînes de
  # classes COMPLÈTES : le scanner Tailwind lit ce fichier, jamais d'interpolation.
  WASPA_LAYERS = [
    [ "water", 1, "bg-waspa-water" ],
    [ "access", 2, "bg-waspa-access" ],
    [ "structures", 3, "bg-waspa-structure" ],
    [ "plants", 4, "bg-waspa-plants" ],
    [ "animals", 5, "bg-waspa-animals" ]
  ].freeze

  # Pastilles des 7 strates canoniques (couleurs du prototype, tokens @theme) +
  # l'aquatique legacy. Chaînes complètes pour le scanner, comme ci-dessus.
  STRATA_CHIPS = {
    "canopy" => "bg-strata-canopy",
    "sub_canopy" => "bg-strata-sub-canopy",
    "shrub" => "bg-strata-shrub",
    "herbaceous" => "bg-strata-herbaceous",
    "ground_cover" => "bg-strata-ground-cover",
    "vine" => "bg-strata-vine",
    "root" => "bg-strata-root",
    "aquatic" => "bg-waspa-water"
  }.freeze

  # #1275 — LE PLAN DIT LA STRATE. Le cercle d'un plant posé sur le canvas était
  # peint en vert du calque Plantes : toute la scène se lisait en une seule
  # couleur alors que la palette, elle, code déjà chaque strate par la sienne.
  # Le plan reprend donc EXACTEMENT les couleurs de la liste — une ciboulette
  # est orange sur la carte comme dans la palette. Sans item de palette (espèce
  # en texte libre) ou sans strate renseignée, on retombe sur le vert du calque :
  # c'est un plant dont la strate est encore tue, pas une strate grise.
  # Chaînes de classes COMPLÈTES pour le scanner Tailwind, comme au-dessus.
  STRATA_FILLS = {
    "canopy" => "fill-strata-canopy",
    "sub_canopy" => "fill-strata-sub-canopy",
    "shrub" => "fill-strata-shrub",
    "herbaceous" => "fill-strata-herbaceous",
    "ground_cover" => "fill-strata-ground-cover",
    "vine" => "fill-strata-vine",
    "root" => "fill-strata-root",
    "aquatic" => "fill-waspa-water"
  }.freeze
  STRATA_STROKES = {
    "canopy" => "stroke-strata-canopy",
    "sub_canopy" => "stroke-strata-sub-canopy",
    "shrub" => "stroke-strata-shrub",
    "herbaceous" => "stroke-strata-herbaceous",
    "ground_cover" => "stroke-strata-ground-cover",
    "vine" => "stroke-strata-vine",
    "root" => "stroke-strata-root",
    "aquatic" => "stroke-waspa-water"
  }.freeze

  # Pastille d'alerte au pire niveau (étiquette canvas, tableau des patches).
  ALERT_BADGE_FILLS = {
    "blocking" => "fill-red-600", "warning" => "fill-amber-500", "info" => "fill-sky-500"
  }.freeze
  ALERT_LEVEL_CHIPS = {
    "blocking" => "bg-red-50 text-red-700 ring-red-200",
    "warning" => "bg-amber-50 text-amber-700 ring-amber-200",
    "info" => "bg-sky-50 text-sky-700 ring-sky-200"
  }.freeze

  # Pastille par NATURE d'élément de calque (panneau F2). Chaînes complètes,
  # comme partout ici — le scanner Tailwind lit ce fichier.
  FEATURE_CHIPS = {
    "water" => "bg-waspa-water", "access" => "bg-waspa-access",
    "structure" => "bg-waspa-structure", "animal" => "bg-waspa-animals"
  }.freeze

  # Écran « Demandes » — l'âge d'une demande, en jours et en couleur. Les seuils
  # suivent le rythme réel du pôle (relances au mois) : fraîche jusqu'à trois
  # semaines, tiède jusqu'à deux mois, froide au-delà — c'est la froide qui doit
  # sauter aux yeux. Chaînes complètes : le scanner Tailwind lit ce fichier.
  REQUEST_AGE_CHIPS = [
    [ 21, "bg-success-50 text-success-700" ],
    [ 60, "bg-amber-50 text-amber-800" ],
    [ Float::INFINITY, "bg-red-50 text-red-700" ]
  ].freeze

  def request_age_days(design) = (Date.current - design.design_received_date).to_i
  def request_age_chip_class(days) = REQUEST_AGE_CHIPS.find { |limit, _| days <= limit }.last

  # Le statut du dernier devis d'une demande, en une pastille : la couleur dit
  # l'ATTENTE — l'ambre (envoyé) attend une réponse du porteur, le vert est
  # gagné, le neutre est encore chez nous.
  def quote_status_chip(quote)
    return [ t("conceptio.requests.no_quote"), "bg-loam-100 text-loam-500" ] if quote.nil?
    case quote.status
    when "accepted" then [ t("conceptio.requests.quote_accepted"), "bg-success-50 text-success-700" ]
    when "sent" then [ t("conceptio.requests.quote_sent", date: l(quote.sent_on || quote.updated_at.to_date, format: :short)),
                       "bg-amber-50 text-amber-800" ]
    else [ t("conceptio.requests.quote_draft", version: quote.version), "bg-loam-100 text-loam-600" ]
    end
  end

  def waspa_layers = WASPA_LAYERS

  # ── #1192 — LE HUB PROPOSE, L'UTILISATEUR DISPOSE ──────────────────────────
  #
  # Les trois familles de calques de l'éditeur se composent au MÊME endroit :
  # l'état servi est déjà le bon (ISC-1214), il n'y a plus d'`apply()` au montage
  # pour corriger la page après coup — donc plus de clignotement sur une scène
  # lourde. Les préférences viennent du contrôleur ; hors de l'éditeur (une vue
  # partagée rendue ailleurs), une préférence vide rend exactement ce que le hub
  # a réglé.
  def layer_prefs = @layer_prefs ||= ConceptioLayerPreferences.new({})

  # F5 — les calques du Géoportail retenus par CE hub, dans l'ordre du catalogue.
  # #1192 — à l'opacité de l'utilisateur quand il en a posé une, à celle du hub
  # sinon. `0` est une valeur (calque éteint), pas une absence.
  def geo_layers
    WalOnMapLayers.for(current_hub).map { |layer, opacity| [ layer, layer_prefs.geo_opacity(layer.key, opacity) ] }
  end

  # Le style d'un `<g data-layer="…">` WASPA, rendu par le serveur : l'œil fermé
  # masque, le cadenas rend le calque intraversable. Les deux se cumulent.
  def waspa_layer_style(key)
    styles = []
    styles << "display:none" if layer_prefs.waspa_hidden?(key)
    styles << "pointer-events:none" if layer_prefs.waspa_locked?(key)
    styles.join(";").presence
  end

  # ── #1322 — LE RAIL GAUCHE SE REPLIE, ET IL ARRIVE DÉJÀ REPLIÉ ─────────────
  #
  # Les deux états sont écrits EN ENTIER, ici, et ils ne diffèrent que par
  # `lg:flex` : le scanner Tailwind lit ce fichier littéralement, une chaîne
  # composée à l'exécution ne produirait aucune classe. Le JS ne recompose rien
  # non plus — il lit ces deux chaînes sur des `data-` de l'élément et les pose
  # telles quelles, si bien qu'un seul endroit décide de l'allure du rail.
  #
  # Sous `lg`, l'aside n'a jamais existé (`hidden` sans palier) : le repli ne
  # change donc rien au mobile, qui a sa propre bande basse.
  RAIL_ASIDE_OPEN = "hidden w-60 flex-none flex-col overflow-y-auto border-r border-loam-200/80 bg-white lg:flex"
  RAIL_ASIDE_COLLAPSED = "hidden w-60 flex-none flex-col overflow-y-auto border-r border-loam-200/80 bg-white"
  # La poignée : 28 px dans le FLUX, jamais en `absolute` — posée par-dessus,
  # elle recouvrirait la barre d'outils du canvas ou se ferait recouvrir par
  # elle, et il aurait fallu accorder deux z-index à la main.
  RAIL_HANDLE_COLLAPSED = "hidden w-7 flex-none flex-col items-center gap-2 border-r border-loam-200/80 bg-white py-3 text-loam-400 transition hover:bg-loam-50 hover:text-loam-700 lg:flex"
  RAIL_HANDLE_OPEN = "hidden w-7 flex-none flex-col items-center gap-2 border-r border-loam-200/80 bg-white py-3 text-loam-400 transition hover:bg-loam-50 hover:text-loam-700"

  def rail_collapsed? = layer_prefs.rail_collapsed?
  def rail_aside_class = rail_collapsed? ? RAIL_ASIDE_COLLAPSED : RAIL_ASIDE_OPEN
  def rail_handle_class = rail_collapsed? ? RAIL_HANDLE_COLLAPSED : RAIL_HANDLE_OPEN

  # #1384 (ISC-1483) — la liste des calques WASPA se replie SEULE, pour rendre
  # sa hauteur à la palette. Même règle que le rail : l'état arrive rendu, et le
  # JS ne fait que basculer `hidden` (classe littérale, présente ici).
  # #1384 (ISC-1487) — LA BANDE BASSE EN ICÔNES QUI S'OUVRENT AU SURVOL.
  #
  # Une pastille carrée au style d'hier (fond blanc, `rounded-xl`, `shadow-md`)
  # porte l'icône ; son libellé est plié (`max-w-0`, `opacity-0`) et se déplie
  # au survol ET au focus clavier. Deux choix qui tiennent le critère :
  #
  # - La transition porte sur `max-width` et `opacity`, jamais sur `width` :
  #   la pastille grandit de la largeur RÉELLE de son libellé, et les voisines
  #   glissent avec elle au même rythme au lieu de sauter.
  # - `group-hover:` de Tailwind v4 est posé sous `@media (hover: hover)` : au
  #   doigt, il ne s'applique jamais, la pastille reste une icône et le toucher
  #   ouvre le panneau directement. Aucune ligne de JavaScript.
  #
  # ≥ 44 px au tactile sous `md` (ISC-511), 36 px au bureau.
  # La couleur du texte n'est PAS dans la base : le bouton offline la bascule
  # (`paintOfflineButton`), et deux couleurs posées ensemble se départagent à
  # l'ordre de la feuille, pas à celui de l'attribut.
  BANDE_PASTILLE_BASE = "group relative flex h-11 min-w-11 cursor-pointer list-none items-center justify-center rounded-xl bg-white px-3 text-xs font-bold shadow-md transition-colors hover:text-brand-700 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-brand-500 md:h-9 md:min-w-9 md:px-[9px]"
  BANDE_LIBELLE = "flex max-w-0 items-center overflow-hidden whitespace-nowrap opacity-0 transition-[max-width,opacity,margin] duration-200 ease-out group-hover:ml-1.5 group-hover:max-w-64 group-hover:opacity-100 group-focus-visible:ml-1.5 group-focus-visible:max-w-64 group-focus-visible:opacity-100 motion-reduce:transition-none"

  def bande_pastille_class = "#{BANDE_PASTILLE_BASE} text-loam-600"
  def bande_pastille_base_class = BANDE_PASTILLE_BASE
  def bande_libelle_class = BANDE_LIBELLE

  WASPA_LAYER_LIST_OPEN = "flex flex-col gap-1"
  WASPA_LAYER_LIST_COLLAPSED = "hidden"

  def waspa_layers_collapsed? = layer_prefs.layers_collapsed?
  def waspa_layer_list_class = waspa_layers_collapsed? ? WASPA_LAYER_LIST_COLLAPSED : WASPA_LAYER_LIST_OPEN

  # Chaînes de classes COMPLÈTES (le scanner Tailwind lit ce fichier, jamais
  # d'interpolation) — mêmes couleurs que celles que le JS bascule au clic.
  def waspa_eye_class(key) = layer_prefs.waspa_hidden?(key) ? "text-loam-300" : "text-brand-600"
  def waspa_lock_class(key) = layer_prefs.waspa_locked?(key) ? "text-amber-600" : "text-loam-300"
  def sketch_eye_class(id) = layer_prefs.sketch_eye_open?(id) ? "text-brand-600" : "text-loam-300"
  def strata_chip_class(strata) = STRATA_CHIPS.fetch(strata, "bg-loam-300")

  # La strate d'un marqueur du plan : elle vit sur l'item de palette (le texte
  # libre n'en porte pas). `nil` retombe sur le vert du calque Plantes.
  def marker_strata(marker) = marker.palette_item&.strata
  def strata_fill_class(strata) = STRATA_FILLS.fetch(strata, "fill-waspa-plants")
  def strata_stroke_class(strata) = STRATA_STROKES.fetch(strata, "stroke-waspa-plants")
  # #1324 — LE RAYON DU HOUPPIER, EN PIXELS MONDE. Le cercle d'un plant dit sa
  # couronne à terme, donc il se mesure : rayon = diamètre/2 converti par
  # l'échelle de la SCÈNE (`px_per_m`, calibration deux points d'ISC-496).
  # Deux refus, et ils sont la même règle — on ne dessine jamais une couronne
  # qu'on ne peut pas mesurer : pas de valeur saisie, pas de cercle (la
  # proposition se lit dans le panneau, elle ne s'affirme pas sur le plan) ;
  # scène non calée, pas de cercle non plus (un rayon sans échelle serait un
  # dessin, pas une mesure).
  def crown_radius_px(marker, concept)
    return nil unless marker.diameter_cm.to_i.positive?
    return nil unless concept&.calibrated?
    px_per_m = concept.px_per_m
    return nil unless px_per_m.to_f.positive?
    radius = (marker.diameter_cm / 100.0 / 2.0) * px_per_m.to_f
    return nil unless radius.positive?
    rounded = radius.round(1)
    # « 120 » et non « 120.0 » : un attribut SVG entier se lit et se teste mieux.
    (rounded % 1).zero? ? rounded.to_i : rounded
  end

  # #1324 — LA PROPOSITION DIT D'OÙ ELLE VIENT. « ex. 6 m (moyenne de l'espèce) »
  # et « ex. 2 m (défaut de la strate arbustive) » ne valent pas la même chose :
  # la première est mesurée au catalogue, la seconde est un ordre de grandeur
  # agronomique. Le placeholder porte les deux nombres et leur provenance ; c'est
  # la même règle que `PlantGrowth::Resolution#indicative?` tient ailleurs.
  def crown_proposal_placeholder(proposal, item)
    return nil if proposal.nil?
    metres = number_with_precision(proposal.metres, precision: 1, strip_insignificant_zeros: true)
    return t("conceptio.editor.marker_panel.diameter_placeholder_species", metres: metres) unless proposal.indicative?
    t("conceptio.editor.marker_panel.diameter_placeholder_strata",
      metres: metres, strata: item.strata_label.to_s.downcase)
  end

  def feature_chip_class(kind) = FEATURE_CHIPS.fetch(kind, "bg-loam-300")
  def alert_badge_fill(level) = ALERT_BADGE_FILLS.fetch(level, "fill-amber-500")
  def alert_level_chip(level) = ALERT_LEVEL_CHIPS.fetch(level, ALERT_LEVEL_CHIPS["warning"])

  # La couleur de marque, servie aux layouts (la meta theme-color) sans écrire
  # de hex dans une vue — le cliquet d'échelle visuelle compte les fichiers.
  def theme_color_hex = "#5b5781"

  # #1326 (ISC-1394) — la carte publique ACTIVE de cette scène, ou `nil`. Une
  # seule requête, et elle ne sert qu'à l'indicateur du chrome : la publication
  # est un enfant spine du Concept, comme les versions.
  # `scene` est le RECORDING de la scène dans l'éditeur (`@concept`) et le
  # recordable ailleurs : on accepte les deux plutôt que de faire dépendre un
  # indicateur d'écran de la forme que la variable a prise à cet endroit-là.
  def conception_active_publication(scene)
    root = scene.is_a?(Recording) ? scene : scene&.recording
    return nil unless root&.recordable_type == "Concept"

    root.children.active.where(recordable_type: "PlanPublication")
        .preload(:recordable).order(created_at: :desc)
        .map(&:recordable).find(&:active?)
  end

  def world_points(points)
    Array(points).map { |x, y| "#{(x.to_f * WORLD_W).round(1)},#{(y.to_f * WORLD_H).round(1)}" }.join(" ")
  end

  # ── #1320 : l'état d'une ligne du rail palette ────────────────────────────
  #
  # Trois états, et rien de plus : il reste à placer, tout est placé, il y en a
  # plus que prévu. Le troisième ne BLOQUE rien — le terrain a toujours raison
  # de la liste, un arbre de plus est un fait, pas une faute : on le signale en
  # ambre et on laisse poser. Le deuxième non plus : la ligne « complète »
  # s'efface, mais reste glissable et cliquable.
  RAIL_STATES = {
    "complete" => { count: "text-loam-400", row: "opacity-60" },
    "over"     => { count: "text-amber-700 bg-amber-50", row: "" },
    "pending"  => { count: "text-loam-600", row: "" }
  }.freeze

  def rail_state(placed, planned)
    return "over" if placed > planned
    return "complete" if placed == planned
    "pending"
  end

  def rail_count_class(state) = RAIL_STATES.fetch(state, RAIL_STATES["pending"])[:count]
  def rail_row_class(state) = RAIL_STATES.fetch(state, RAIL_STATES["pending"])[:row]

  # L'infobulle de la ligne : ce qui reste, ou ce qui dépasse, en toutes
  # lettres. Une ligne complète n'a rien à ajouter au « 5 / 5 » qu'elle porte.
  def rail_count_hint(state, placed, planned)
    case state
    when "over"     then t("conceptio.editor.palette_rail.over", count: placed - planned)
    when "pending"  then t("conceptio.editor.palette_rail.remaining", count: planned - placed)
    else t("conceptio.editor.palette_rail.complete")
    end
  end

  # Quantité d'un patch depuis le préchargement de l'éditeur quand il existe —
  # l'étiquette de chaque patch ne coûte alors aucune requête.
  def patch_quantity(recording)
    items = (@items_by_patch || {})[recording.id]
    items ? items.sum { |r| r.recordable.quantity } : recording.recordable.quantity_total
  end

  # Étiquette d'un patch sur le canvas : nom · quantité (· surface si calée).
  def patch_canvas_label(patch, quantity: nil)
    parts = [ patch.name ]
    parts << t("conceptio.editor.label_plants", count: quantity || patch.quantity_total)
    parts << "#{number_with_precision(patch.area_m2, precision: 1, strip_insignificant_zeros: true)} m²" if patch.area_m2
    parts.join(" · ")
  end

  # Densité résultante d'une quantité sur une surface (D5) — nil si la scène
  # n'est pas calée. Affichage : `density_label`.
  def density_of(quantity, area)
    return nil if area.nil? || area.zero?
    quantity / area
  end

  def density_label(density)
    return "–" if density.nil?
    # « 0 /m² » MENTAIT. Un plant sur 294 m² fait 0,0034/m² : arrondi à deux
    # décimales, il s'affichait « 0 /m² », c'est-à-dire « aucun » — alors qu'il y
    # a bien quelque chose de planté, très clairsemé. Le cas se produit à chaque
    # calage : on compose avant de connaître la surface, puis l'échelle arrive et
    # la densité devient minuscule. On dit le SEUIL plutôt qu'un zéro faux.
    return "< 0,01 /m²" if density.positive? && density < 0.01
    "#{number_with_precision(density, precision: 2, strip_insignificant_zeros: true)} /m²"
  end

  # Le nom d'un plant placé, tel qu'on le dit au suivi : le nom commun de la
  # palette d'abord (c'est celui qui est sur l'étiquette), le latin en repli.
  def marker_plant_name(marker)
    marker.palette_item&.display_name.presence || marker.display_species.presence ||
      t("conceptio.followup.unnamed_plant")
  end

  # Ce que la règle `Densité` juge vraiment : le total d'une strate sur le patch,
  # pas la ligne d'une espèce. Le panneau de composition doit afficher CE
  # nombre — sinon l'alerte et la composition parlent de deux choses différentes
  # et le designer ne peut pas relier l'une à l'autre.
  def strata_density_rows(items, area)
    return [] if area.nil? || area.zero?
    items.group_by { |item| item.palette_item.strata }.filter_map do |strata, group|
      total = group.sum(&:quantity)
      next if total < 1
      range = StrataDensity.range_for(strata)
      density = total / area
      { strata: strata, label: group.first.palette_item.strata_label, density: density,
        range: range, out: range ? !range.cover?(density) : false }
    end
  end

  def density_range_label(strata)
    range = StrataDensity.range_for(strata)
    return nil unless range
    min = number_with_precision(range.min, precision: 2, strip_insignificant_zeros: true)
    max = number_with_precision(range.max, precision: 2, strip_insignificant_zeros: true)
    t("conceptio.editor.composition.density_range", min: min, max: max)
  end

  # Colonnes du « tableur vivant » par vue (PRD §6.2) — chaque clé est rendue
  # par `_palette_cell` et titrée par `conceptio.editor.palette.cols.*`.
  PALETTE_COLUMNS = {
    "selection" => %w[common_name latin strata functions edible native hardiness exposure water roots status],
    "supply" => %w[name supplier availability unit_price conditioning lead_time],
    # `quantity` (le PRÉVU, saisi) précède `assigned_quantity` (le COMPOSÉ, dérivé
    # de `PlantedQuantities`) : « on prévoit 50 arbustes, on en a composé 12 » est
    # la phrase que le designer a besoin de lire, et elle se lit de gauche à
    # droite. Les deux nombres restent DEUX notions — le prévu ne s'additionne
    # jamais au composé, et ne passe pas par `PlantedQuantities`.
    "quantities" => %w[name strata_ro target_density spacing assigned_area quantity assigned_quantity],
    # `waspa_order` retirée le 2026-08-12 (décision 13) : elle affichait
    # « 4 · Plantation » sur CHAQUE ligne de CHAQUE palette — un specimen
    # appartient toujours au calque Plantation. Une colonne constante prend de la
    # largeur sur un tableau déjà large sans rien apprendre à personne.
    "worksite" => %w[name planting_period soil_preparation protection notes],
    "maintenance" => %w[name pruning first_year_watering recurring_care productivity]
  }.freeze

  def palette_columns(view) = PALETTE_COLUMNS.fetch(view)

  # Badge surface du header éditeur (PRD §6.1) : hectares dès 1 000 m² —
  # le prototype dit « 0,82 ha », pas « 8200 m² » — m² en dessous.
  def design_area_badge(area_m2)
    return nil if area_m2.blank? || area_m2.to_f <= 0
    area = area_m2.to_f
    if area >= 1_000
      "#{number_with_precision(area / 10_000, precision: 2, strip_insignificant_zeros: true)} ha"
    else
      "#{number_with_precision(area, precision: 1, strip_insignificant_zeros: true)} m²"
    end
  end

  # T8a — le libellé de dispo pépinière (le test-grep D14 interdit le nom de
  # la classe dans les vues : on passe par ici).
  def availability_status_label(status) = NurseryAvailability.status_label(status)

  # Rusticité : la colonne affichait la valeur BRUTE de Planto, et le catalogue
  # réel est hétérogène — 415 espèces portent « zone-5 », les autres écrivent la
  # température (« -15°C », « -25/-30°C (USDA 4) », « - 40C° »). Le designer lisait
  # donc « zone-5 », un identifiant à trait d'union, là où My Semisto affichait
  # déjà « Z5 » pour la même donnée : deux traitements pour une seule vérité, et
  # c'est Conceptio qui avait le mauvais. La normalisation est celle de
  # `Plant::Vocabulary.canonical_zone` (elle sait lire les deux écritures et
  # retient la température la plus basse annoncée).
  def hardiness_label(raw)
    zone = Plant::Vocabulary.canonical_zone(raw)
    return nil if zone.nil?
    t("conceptio.editor.palette.hardiness_zone", zone: zone)
  end

  # Libellé canonique d'une écriture botanique hétérogène (« S », « MO »…) —
  # la normalisation vit dans Plant::Vocabulary, jamais ici.
  def plant_facet_label(facet, raw)
    return nil if raw.blank?
    key = Plant::Vocabulary.canonical(facet, raw)
    key ? Plant::Vocabulary.label(facet, key) : raw
  end

  # ── ISC-925 (#1050) — LE FIL DES SOUS-PAGES DE L'OUTIL « CONCEPTION » ────────
  #
  # Depuis l'epic #1014, « Conception » est un OUTIL DU PROJET : sa page racine
  # rend dans le shell Projecto avec sa barre permanente et son fil « Projet ›
  # Conception ». Ses sous-pages — analyse, devis, suivi, photos de chantier —
  # étaient restées en arrière, avec un petit lien « retour » pour seul repère :
  # on y arrivait sans savoir de quel projet on parlait.
  #
  # Le fil s'arrête au PROJET puis à l'OUTIL. Le titre de la page courante n'y
  # figure jamais — il est en grand juste dessous (convention `perma_toolbar`,
  # même choix que le bilan d'une formation, `participant_lists/finances/show`).
  # À l'écran, l'ensemble se lit donc bien « Terranova › Conception › Photos de
  # chantier », mais chaque MAILLON du fil mène quelque part.
  #
  # Sans outil `plan` posé, le fil s'arrête au projet : annoncer « Conception »
  # sans page derrière serait un lien mort.
  def conception_crumbs(design, concept)
    return [ [ design.name, project_path(design) ] ] if concept.nil?

    recording_crumbs(concept, extra: [ [ concept.title, concept_path(concept) ] ])
  end

  # La durée d'une vidéo Immich, telle qu'un lecteur l'écrit : « 0:07 », « 4:32 »,
  # « 1:02:11 ». Immich la range en « HH:MM:SS.mmm » — brute, elle se lirait
  # « 00:00:07.310000 » sur une vignette.
  def media_duration_label(media)
    seconds = media.duration_seconds
    return nil if seconds.nil? || seconds < 1

    total = seconds.round
    hours, remainder = total.divmod(3600)
    minutes, seconds_list = remainder.divmod(60)
    return format("%d:%02d:%02d", hours, minutes, seconds_list) if hours.positive?

    format("%d:%02d", minutes, seconds_list)
  end

  # ISC-930 (#1051) — le LOSANGE d'une épingle posée à la main, dans les unités
  # de la scène. La forme est le premier signe qui distingue une position
  # affirmée d'une position mesurée : elle tient sans la couleur, donc elle tient
  # sur un rapport imprimé en noir et blanc.
  def worksite_manual_pin_points(cx, cy, radius = 13)
    [ [ cx, cy - radius ], [ cx + radius, cy ], [ cx, cy + radius ], [ cx - radius, cy ] ]
      .map { |x, y| "#{x.round(1)},#{y.round(1)}" }.join(" ")
  end
end
