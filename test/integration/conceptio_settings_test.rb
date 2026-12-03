require "test_helper"

# F5 (retour d'usage de Michael, 2026-08-12) — « Ce serait pratique de pouvoir
# paramétrer, dans Conceptio, les calques WalOnMap disponibles. Il y aura
# sûrement d'autres paramètres par la suite. »
#
# Trois calques étaient écrits en dur dans la vue de l'éditeur. Le Géoportail
# wallon en publie des centaines : ce banc tient le catalogue, le réglage par
# hub, et surtout la GARANTIE DE NON-RÉGRESSION — un hub qui n'a rien paramétré
# voit exactement ce qu'il voyait hier.
class ConceptioSettingsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "an unconfigured hub sees exactly yesterday's three layers, plus the contours" do
    assert_equal %w[ortho hillshade mns topo], WalOnMapLayers.for(@hub.reload).map { |l, _| l.key }
    assert_equal [ 100, 55, 0, 100 ], WalOnMapLayers.for(@hub.reload).map { |_, opacity| opacity }
  end

  test "the settings screen lists the catalogue with its sources" do
    get conceptio_settings_path

    assert_response :success
    assert_select "[data-testid=settings-layers]"
    assert_select "[data-testid=layer-row-soils]" do
      assert_select "[data-testid=layer-enabled-soils]"
      assert_select "span", text: "Carte des sols"
      assert_select "span", text: "SOL_SOUS_SOL/CNSW__PRINC_TYPES_SOLS"
    end
    assert_select "[data-testid=layer-enabled-ortho][checked]"
    assert_select "[data-testid=layer-enabled-flood][checked]", count: 0
  end

  test "choosing layers changes what the editor offers, in catalogue order" do
    patch conceptio_settings_path, params: {
      enabled: { "soils" => "1", "ortho" => "1", "topo" => "1" },
      opacity: { "soils" => "45", "ortho" => "100", "topo" => "100" }
    }

    assert_redirected_to conceptio_settings_path
    chosen = WalOnMapLayers.for(@hub.reload)
    assert_equal %w[ortho soils topo], chosen.map { |l, _| l.key },
                 "l'ordre d'empilement est celui du catalogue — fond, thématiques, courbes"
    assert_equal 45, chosen.find { |l, _| l.key == "soils" }.last
  end

  test "an opacity is clamped, and an unknown key is ignored" do
    patch conceptio_settings_path, params: {
      enabled: { "ortho" => "1", "ferraris" => "1", "chimeres" => "1" },
      opacity: { "ortho" => "540", "ferraris" => "-20", "chimeres" => "100" }
    }

    chosen = WalOnMapLayers.for(@hub.reload).to_h { |layer, opacity| [ layer.key, opacity ] }
    assert_equal({ "ortho" => 100, "ferraris" => 0 }, chosen)
  end

  test "unchecking everything falls back to the default rather than a blind scene" do
    patch conceptio_settings_path, params: { enabled: {}, opacity: {} }

    assert_equal WalOnMapLayers::DEFAULT.keys, WalOnMapLayers.for(@hub.reload).map { |l, _| l.key }
  end

  test "a thematic layer carries the dpi that makes it draw at garden scale" do
    url = WalOnMapClient.image_url("soils", xmin: 190_000, ymin: 107_500, xmax: 190_400, ymax: 107_725)

    assert_includes url, "SOL_SOUS_SOL%2FCNSW__PRINC_TYPES_SOLS/MapServer/export".sub("%2F", "/")
    assert_includes url, "dpi=192", "sans dpi, la couche rend une image vide à l'échelle d'un jardin"
    # L'ortho, elle, est une image : son détail natif ne se négocie pas.
    assert_not_includes WalOnMapClient.image_url("ortho", xmin: 1, ymin: 2, xmax: 3, ymax: 4), "dpi="
  end

  # #1192 (ISC-1206/1207) — les deux calques demandés par Michael le 2026-09-10
  # sont dans la liste de l'écran, avec leur libellé FR et leur service.
  test "the cadastre and the 2021 flood map show up in the settings list" do
    get conceptio_settings_path

    assert_select "[data-testid=layer-row-cadastre]" do
      assert_select "span", text: "Plan parcellaire cadastral"
      assert_select "span", text: "PLAN_REGLEMENT/CADMAP_PARCELLES"
    end
    assert_select "[data-testid=layer-row-flood-2021]" do
      assert_select "span", text: "Zones inondées (juillet 2021)"
      assert_select "span", text: "EAU/ZONES_INONDEES"
    end
  end

  test "a computed layer has no image URL to ask for" do
    assert_raises(KeyError) { WalOnMapClient.image_url("topo", xmin: 1, ymin: 2, xmax: 3, ymax: 4) }
  end

  test "a member reads the settings but cannot write them" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")

    get conceptio_settings_path
    assert_response :success
    assert_select "[data-testid=settings-readonly]"
    assert_select "[data-testid=settings-save]", count: 0

    patch conceptio_settings_path, params: { enabled: { "ferraris" => "1" } }
    assert_response :redirect
    assert_equal WalOnMapLayers::DEFAULT.keys, WalOnMapLayers.for(@hub.reload).map { |l, _| l.key }
  end

  test "without the conceptio grant the settings are refused" do
    InterfaceGrant.where(user: @user, hub: @hub, interface: "conceptio").destroy_all
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")

    get conceptio_settings_path

    assert_response :redirect
  end

  test "the editor renders the configured layers, and only those" do
    design = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user, access: "all_access")
    scene = Recording.compose!(bucket: design, creator: @user,
                               recordable: Concept.new(width_m: 40, height_m: 22.5,
                                                       calibration: { "px_per_m" => 40 },
                                                       geo: { "anchor" => { "x" => 190_000, "y" => 107_500 },
                                                              "grid" => [ [ 100.0, 101.0 ], [ 102.0, 103.0 ] ] }),
                               title: "Concept")
    Tool.create!(project: design, kind: "plan", root_recording: scene, position: 99)
    WalOnMapLayers.store!(@hub, { "ortho" => 100, "ferraris" => 30 })

    get project_conception_editor_path(design)

    assert_select "[data-geo-image=ortho]"
    assert_select "[data-geo-image=ferraris]"
    assert_select "[data-geo-image=hillshade]", { count: 0 }, "un calque retiré ne se télécharge plus"
    assert_select "[data-testid=geo-layer-ferraris]"
    assert_select "[data-testid=geo-layer-mns]", count: 0
  end
end
