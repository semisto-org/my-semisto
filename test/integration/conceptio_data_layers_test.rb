require "test_helper"

# 7b.4-V1 T8b (ISC-500) — les calques WalOnMap par les routes : préparation
# (grille MNT stubée → cache par projet), courbes rendues + mention source,
# changement d'équidistance et réaffichage SANS AUCUN appel réseau.
class ConceptioDataLayersTest < ActionDispatch::IntegrationTest
  SLOPE = Array.new(6) { (0..7).map { |c| 100.0 + c * 3 } }.freeze

  # Minitest 6 n'embarque plus minitest/mock : stub manuel, restauré en ensure.
  def with_grid_stub(callable)
    singleton = WalOnMapClient.singleton_class
    original = WalOnMapClient.method(:fetch_grid)
    singleton.send(:define_method, :fetch_grid) { |**kw| callable.call(**kw) }
    yield
  ensure
    singleton.send(:define_method, :fetch_grid, original)
  end

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: "conceptio")
    @design = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user, access: "all_access")
    @scene = Recording.compose!(bucket: @design, creator: @user,
                                recordable: Concept.new(width_m: 40, height_m: 22.5), title: "Concept")
    Tool.create!(project: @design, kind: "plan", root_recording: @scene, position: 99)

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "preparing anchors the scene, caches the grid, renders contours and the SPW mention" do
    calls = 0
    with_grid_stub(->(**) { calls += 1; SLOPE }) do
      patch conception_data_layers_path, params: { concept_id: @scene.id, data_layers: { lambert_x: "185000", lambert_y: "128000" } }
    end
    assert_redirected_to project_conception_editor_path(@design)
    assert_equal 1, calls
    concept = @scene.recordable.reload
    assert concept.geo_anchored?
    assert_equal SLOPE, concept.geo["grid"]
    assert_equal({ xmin: 184980.0, ymin: 127988.8, xmax: 185020.0, ymax: 128011.3 },
                 concept.geo_bbox.transform_values(&:to_f))

    # Le réaffichage (et l'équidistance) ne rappellent JAMAIS WalOnMap.
    with_grid_stub(->(**) { raise "appel interdit au réaffichage" }) do
      get project_conception_editor_path(@design)
      assert_select "[data-testid=contours] polyline[data-contour-level]", minimum: 3
      # La mention de source cohabite avec le lien vers les réglages (F5).
      assert_select "[data-testid=geo-source]", text: /Source : SPW — MNT LiDAR 2021-2022/
      assert_select "[data-testid=configure-layers]"
      assert_select "[data-testid=altitude-range]", text: /Altitudes 100.*121/

      get project_conception_editor_path(@design, eq: 1)
      fine = css_select("[data-testid=contours] polyline").size
      get project_conception_editor_path(@design, eq: 5)
      coarse = css_select("[data-testid=contours] polyline").size
      assert_operator fine, :>, coarse, "l'équidistance recalcule du cache"
    end
  end

  test "an uncalibrated scene refuses anchoring with the canonical alert" do
    @scene.recordable.update!(width_m: nil, height_m: nil)
    patch conception_data_layers_path, params: { concept_id: @scene.id, data_layers: { lambert_x: "185000", lambert_y: "128000" } }
    assert_equal "Cale d'abord l'échelle de la scène — l'emprise réelle en dépend.", flash[:alert]
  end

  test "a WalOnMap failure lands as a soft alert, nothing cached" do
    with_grid_stub(->(**) { raise "timeout" }) do
      patch conception_data_layers_path, params: { concept_id: @scene.id, data_layers: { lambert_x: "185000", lambert_y: "128000" } }
    end
    assert_equal "WalOnMap n'a pas répondu — réessaie dans un instant.", flash[:alert]
    assert_not @scene.recordable.reload.geo_anchored?
  end

  test "a reader cannot prepare the layers" do
    patch conception_role_path, params: { design_id: @design.id, role: "reader" }
    with_grid_stub(->(**) { raise "ne devrait pas être appelé" }) do
      patch conception_data_layers_path, params: { concept_id: @scene.id, data_layers: { lambert_x: "185000", lambert_y: "128000" } }
    end
    assert_not @scene.recordable.reload.geo_anchored?
  end
end
