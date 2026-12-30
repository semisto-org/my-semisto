require "test_helper"

# ISC-1379→1384 (#1324) — LE CERCLE D'UN PLANT EST SON HOUPPIER ATTENDU.
#
# « Le cercle que tu as autour des plantes, c'est censé représenter le houppier à
# terme. Le tilleul, par exemple, on devrait pouvoir dire : fais-nous un houppier
# de tant de mètres » (Michael, 2026-09-19). Avant cette nuit, le cercle ne
# mesurait RIEN : un rayon de 9 px monde, identique pour un chêne et pour une
# ciboulette, et une colonne `diameter_cm` que l'import legacy remplissait sans
# que personne ne l'écrive ni ne la lise.
#
# Ce que ce banc tient, bout à bout : la saisie et sa garde, le dessin à
# l'échelle sur LES DEUX familles de plants, les deux refus de dessiner (pas de
# valeur / pas d'échelle), la survie du houppier à travers une version, et sa
# sortie sur les trois documents qui quittent l'écran — le PDF, le CSV, l'API.
class ConceptioCrownTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Les Houppiers", kind: "design", creator: @user, access: "all_access")
    # Scène calée à 40 px/m : un houppier de 6 m y fait 120 px monde de rayon.
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 40, height_m: 22.5,
                                                        calibration: { "px_per_m" => 40 }),
                                title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    @noyer = compose(PaletteItem.new(name: "Juglans regia", common_name: "Noyer", strata: "canopy"))
    @cassis = compose(PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier", strata: "shrub"))
    @patch = compose(Patch.new(name: "Verger nord", vertices: [ [ 0.1, 0.1 ], [ 0.4, 0.1 ], [ 0.4, 0.4 ] ]), parent: @scene)
    @ligne = compose(PatchItem.new(palette_item: @cassis.recordable, quantity: 3), parent: @patch)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def compose(recordable, parent: nil)
    Recording.compose!(bucket: @design, creator: @user, parent: parent, recordable: recordable,
                       title: recordable.respond_to?(:display_name) ? recordable.display_name : nil)
  end

  def place_isolated(item = @noyer, x: 0.8, y: 0.2)
    post conception_plant_markers_path, params: {
      concept_id: @scene.id, palette_item_id: item.recordable.id, x: x, y: y
    }
    Recording.where(recordable_type: "PlantMarker").order(:id).last
  end

  # ── ISC-1379 — le panneau porte le diamètre attendu ───────────────────────

  test "le panneau d'un plant porte le champ du houppier, en mètres" do
    marker = place_isolated

    get conception_plant_marker_path(marker)

    assert_response :success
    assert_select "[data-testid=marker-diameter]", 1
    assert_select "[data-testid=marker-diameter-default]", 1, "la proposition se reprend d'un geste"
  end

  test "une saisie en mètres se range en centimètres entiers" do
    marker = place_isolated

    patch conception_plant_marker_path(marker), params: { plant_marker: { diameter_m: "6" } }

    assert_response :see_other
    assert_equal 600, marker.reload.recordable.reload.diameter_cm
    assert_equal 6.0, marker.recordable.diameter_m
  end

  test "un champ vidé retire le houppier, sans jamais écrire zéro" do
    marker = place_isolated
    patch conception_plant_marker_path(marker), params: { plant_marker: { diameter_m: "6" } }

    patch conception_plant_marker_path(marker), params: { plant_marker: { diameter_m: "" } }

    assert_nil marker.reload.recordable.reload.diameter_cm
  end

  # 50 m est le plus large houppier d'Europe : au-delà, la saisie est une faute
  # de frappe (60 pour 6), et un plan qui l'accepte dessine un disque qui avale
  # la scène entière.
  test "un houppier de 60 m est refusé, et le refus le DIT" do
    marker = place_isolated

    patch conception_plant_marker_path(marker), params: { plant_marker: { diameter_m: "60" } }

    assert_nil marker.reload.recordable.reload.diameter_cm
    assert_equal I18n.t("conceptio.editor.marker_panel.invalid_diameter"), flash[:alert]

    patch conception_plant_marker_path(marker), params: { plant_marker: { diameter_m: "60" } }, as: :json
    assert_response :unprocessable_content
  end

  # La garde vit au MODÈLE, pas au contrôleur : l'API polymorphe compose des
  # PlantMarker sans jamais passer par `Conception::PlantMarkersController`.
  test "la garde des 50 m tient aussi hors du panneau" do
    too_wide = PlantMarker.new(x: 0.5, y: 0.5, diameter_cm: 5_001)
    assert_not too_wide.valid?
    assert too_wide.errors.include?(:diameter_cm)

    assert_not PlantMarker.new(x: 0.5, y: 0.5, diameter_cm: 0).valid?, "zéro n'est pas un houppier"
    assert PlantMarker.new(x: 0.5, y: 0.5, diameter_cm: nil).valid?, "rien est une réponse"
    assert PlantMarker.new(x: 0.5, y: 0.5, diameter_cm: 5_000).valid?
  end

  # La proposition ne s'écrit jamais toute seule : elle se LIT, avec sa source.
  test "la proposition vient de l'espèce mesurée, du défaut de strate sinon" do
    species = Plant::Species.create!(latin_name: "Tilia cordata", common_names_fr: "Tilleul",
                                    plant_type: "tree", spread_min_cm: 800, spread_max_cm: 1_200)
    linden = compose(PaletteItem.new(name: "Tilia cordata", common_name: "Tilleul",
                                      strata: "canopy", plant_species: species))
    measure = place_isolated(linden, x: 0.3, y: 0.3).recordable
    default = place_isolated(@cassis, x: 0.6, y: 0.6).recordable

    assert_equal 10.0, measure.proposed_diameter_m, "la moyenne min/max de l'espèce"
    assert_not measure.proposed_crown.indicative?
    assert_equal PlantGrowth::SPREAD_BY_STRATA.fetch("shrub"), default.proposed_diameter_m
    assert default.proposed_crown.indicative?, "un défaut de strate se dit comme tel"

    # Sans item de palette, l'espèce est encore du texte libre : rien à proposer.
    free = compose(PlantMarker.new(x: 0.1, y: 0.9, species_name: "à identifier"), parent: @scene)
    assert_nil free.recordable.proposed_crown
  end

  test "le bouton « reprendre la proposition » écrit la valeur proposée" do
    marker = place_isolated(@cassis, x: 0.6, y: 0.6)
    proposed = marker.recordable.proposed_diameter_m

    patch conception_plant_marker_path(marker), params: { plant_marker: { diameter_m: proposed.round(1) } }

    assert_equal (proposed * 100).round, marker.reload.recordable.reload.diameter_cm
  end

  # ── ISC-1380 — le cercle est le houppier, à l'échelle ─────────────────────

  test "le plan dessine le houppier à l'échelle, sur les deux familles de plants" do
    isolated = place_isolated
    isolated.recordable.update!(diameter_cm: 600)
    in_patch = compose(PlantMarker.new(x: 0.2, y: 0.2, palette_item: @cassis.recordable, diameter_cm: 200),
                         parent: @patch)

    get project_conception_editor_path(@design)

    assert_response :success
    # 6 m de diamètre, 3 m de rayon, 40 px/m → 120 px monde.
    assert_select "[data-marker-id=#{isolated.id}] circle[data-testid=marker-crown][r='120']", 1
    # 2 m de diamètre → 40 px monde : la ciboulette ne fait pas le même rond que le chêne.
    assert_select "[data-marker-id=#{in_patch.id}] circle[data-testid=marker-crown][r='40']", 1
    # Le disque numéroté ne bouge pas : un houppier de 15 m ne grossit pas le
    # numéro, un houppier de 40 cm ne rend pas le plant incliquable.
    assert_select "[data-marker-id=#{isolated.id}] circle[r='9']", 1
    assert_select "[data-marker-id=#{isolated.id}] circle[r='13.5']", 1, "l'anneau dit « isolé », pas « houppier »"
    assert_select "[data-marker-id=#{isolated.id}] circle[data-testid=marker-crown][pointer-events=none]", 1,
                  "on attrape le plant, pas sa couronne"
  end

  test "le houppier prend la couleur de la strate du plant" do
    isolated = place_isolated
    isolated.recordable.update!(diameter_cm: 600)

    get project_conception_editor_path(@design)

    assert_select "[data-marker-id=#{isolated.id}] circle[data-testid=marker-crown].fill-strata-canopy", 1
    assert_select "[data-marker-id=#{isolated.id}] circle[data-testid=marker-crown].stroke-strata-canopy", 1
  end

  # On ne dessine pas la proposition : elle se lit dans le panneau, elle ne
  # s'affirme pas sur le plan.
  test "sans valeur saisie, aucun houppier n'est dessiné" do
    place_isolated

    get project_conception_editor_path(@design)

    assert_select "[data-testid=marker-crown]", 0
  end

  test "sur une scène non calée, pas de houppier — et le panneau le dit" do
    marker = place_isolated
    marker.recordable.update!(diameter_cm: 600)
    @scene.recordable.update!(width_m: nil, height_m: nil, calibration: {})

    get project_conception_editor_path(@design)
    assert_select "[data-testid=marker-crown]", 0, "un rayon sans échelle serait un dessin, pas une mesure"

    get conception_plant_marker_path(marker)
    assert_select "[data-testid=marker-diameter-uncalibrated]", 1
    assert_select "[data-alert-rule=scale]", 1, "c'est l'alerte Échelle, dite là où elle se décide"
  end

  test "le houppier vit dans le même groupe que le plant, donc il suit le drag" do
    marker = place_isolated
    marker.recordable.update!(diameter_cm: 600)

    get project_conception_editor_path(@design)

    # Le `<g>` porte le `transform` de la position : déplacer le plant déplace
    # tout ce qu'il contient, houppier compris, sans une ligne de JS de plus.
    assert_select "g.cn-placed-marker[data-marker-id=#{marker.id}][transform]" do
      assert_select "circle[data-testid=marker-crown]", 1
    end

    patch conception_plant_marker_path(marker), params: { plant_marker: { x: 0.33, y: 0.44 } }, as: :json
    assert_response :ok
    assert_equal 600, marker.reload.recordable.reload.diameter_cm, "le drag ne perd pas le houppier"
  end

  # ── ISC-1381 — les versions n'oublient plus le houppier ───────────────────

  test "une version capturée puis restaurée rend son houppier au plant" do
    isolated = place_isolated
    isolated.recordable.update!(diameter_cm: 600)
    compose(PlantMarker.new(x: 0.2, y: 0.2, palette_item: @cassis.recordable, diameter_cm: 200), parent: @patch)

    dump = DesignVersion.capture(@scene)
    version = DesignVersion.new(kind: "named", note: "avant", snapshot: dump[:snapshot], metrics: dump[:metrics])
    Recording.compose!(bucket: @design, creator: @user, parent: @scene, recordable: version, title: "avant")

    isolated.recordable.update!(diameter_cm: 1_200)
    version.restore_into!(@scene, actor: @user)

    diameters = @design.recordings.active.where(recordable_type: "PlantMarker")
                       .map { |r| r.recordable.diameter_cm }.compact.sort
    assert_equal [ 200, 600 ], diameters, "le houppier d'origine revient, dans les deux familles"
  end

  test "un snapshot ancien, sans la clé, se restaure sans erreur" do
    former = DesignVersion.new(kind: "named", snapshot: {
      "concept" => { "width_m" => 40, "height_m" => 22.5, "calibration" => { "px_per_m" => 40 } },
      "patches" => [], "features" => [], "palette" => [],
      "scene_markers" => [ { "x" => 0.5, "y" => 0.5, "number" => 1, "species_name" => "Noyer" } ]
    }, metrics: {})
    Recording.compose!(bucket: @design, creator: @user, parent: @scene, recordable: former, title: "legacy")

    assert former.restore_into!(@scene, actor: @user)
    restored = @design.recordings.active.where(recordable_type: "PlantMarker").first.recordable
    assert_nil restored.diameter_cm
  end

  # ── ISC-1382 — le plan imprimé et l'export le portent ─────────────────────

  test "le plan imprimé dessine les houppiers, et seulement quand ils existent" do
    marker = place_isolated

    get project_plan_pdf_path(@design)
    assert_response :success
    without = HexaPDF::Document.new(io: StringIO.new(response.body)).pages.first.contents.to_s
    assert_no_match(/\n0\.6 w\n/, without, "sans valeur saisie, aucune couronne sur le papier")

    marker.recordable.update!(diameter_cm: 600)
    get project_plan_pdf_path(@design)
    with = HexaPDF::Document.new(io: StringIO.new(response.body)).pages.first.contents.to_s
    # Le contour de la couronne est le SEUL trait à 0,6 pt du document (le cadre
    # est à 0,5, le patch à 1,2, la barre d'échelle à 1, le cartouche à 0,8).
    assert_match(/\n0\.6 w\n/, with, "la couronne est tracée sous le plant")
    assert_operator with.length, :>, without.length, "le houppier ajoute des courbes, il n'en retire pas"
  end

  test "l'export de plantation porte le houppier attendu" do
    marker = place_isolated
    marker.recordable.update!(diameter_cm: 600)
    compose(PlantMarker.new(x: 0.2, y: 0.2, palette_item: @cassis.recordable, diameter_cm: 200), parent: @patch)
    compose(PlantMarker.new(x: 0.25, y: 0.2, palette_item: @cassis.recordable, diameter_cm: 400), parent: @patch)

    get project_planting_export_path(@design, format: :csv)

    assert_response :success
    rows = CSV.parse(response.body)
    column = rows.first.index(I18n.t("conceptio.editor.planting_export.crown"))
    assert column, "la colonne « Houppier attendu (m) » existe"
    values = rows.drop(1).map { |row| row[column] }
    assert_includes values, "6.0", "le sujet isolé porte son houppier"
    assert_includes values, "2.0–4.0", "une ligne aux houppiers inégaux sort en intervalle, pas en moyenne"
  end

  # ── ISC-1383 — l'API dit la même chose ────────────────────────────────────

  test "l'API rend le houppier qu'elle accepte en écriture" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }
    marker = place_isolated
    marker.recordable.update!(diameter_cm: 600)

    get "/api/v1/recordings/#{marker.id}", headers: auth

    assert_response :success
    body = JSON.parse(response.body)
    charge = body["recording"] || body
    assert_equal 600, charge.dig("plant_marker", "diameter_cm"),
                 "l'écriture acceptait déjà `diameter_cm` ; la lecture le rend enfin"
  end
end
