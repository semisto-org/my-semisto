require "test_helper"

# L'outil « Semisto Designer » (demande Michael, 2026-10-07) : on colle l'URL
# d'une carte du Designer, la tuile montre la même carte que la liste
# « Mes cartes » là-bas — croquis du terrain, étapes, palette, surface.
#
# Aucun test n'appelle le Designer : la lecture est gardée sur l'instance
# (`Tool#designer_card`), posée par `DesignerMapRefreshJob`, et c'est cette
# lecture que la tuile rend.
class DesignerMapToolTest < ActionDispatch::IntegrationTest
  CARTE = {
    "id" => 14, "name" => "Flaya", "url" => "https://designer.semisto.org/maps/14",
    "stage" => "design", "area_m2" => 1893.6, "updated_at" => "2026-10-06T23:05:13+02:00",
    "boundary" => [ [ [ 4.9787, 50.3429 ], [ 4.9782, 50.3428 ], [ 4.9782, 50.3434 ], [ 4.9786, 50.3434 ] ] ],
    "palette" => { "canopy" => 2, "shrub" => 60, "herbaceous" => 12 },
    "placed" => 169,
    "plants" => [ [ 4.9784, 50.3431, "shrub" ], [ 4.9785, 50.3432, "canopy" ] ],
    "water" => [], "fetched_at" => Time.current.iso8601
  }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Jardin de Flaya", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "on ajoute une carte du Designer depuis « Ajouter un outil »" do
    assert_difference -> { Tool.where(kind: "designer_map").count }, 1 do
      post project_tools_path(@project), params: { kind: "designer_map", url: "https://designer.semisto.org/maps/14" }
    end

    outil = @project.tools.find_by(kind: "designer_map")
    assert_equal 14, outil.designer_map_id
  end

  test "le sélecteur d'outils propose le Semisto Designer" do
    get edit_project_path(@project, ancienne: 1)

    assert_response :success
    assert_select "select#kind option[value=designer_map]", count: 1
  end

  # Une URL qui n'est pas celle d'une carte ne donne pas une tuile muette : le
  # refus se dit, en français.
  test "une URL qui n'est pas une carte du Designer est refusée" do
    assert_no_difference -> { Tool.where(kind: "designer_map").count } do
      post project_tools_path(@project), params: { kind: "designer_map", url: "https://example.org/jardin" }
    end
    follow_redirect!
    get edit_project_path(@project, ancienne: 1)
    assert_match "carte du Semisto Designer", response.body
  end

  test "plusieurs cartes cohabitent sur un même projet" do
    @project.install_tool!(kind: "designer_map", creator: @user, url: "https://designer.semisto.org/maps/14")

    assert_difference -> { Tool.where(kind: "designer_map").count }, 1 do
      post project_tools_path(@project), params: { kind: "designer_map", url: "https://designer.semisto.org/maps/15" }
    end
  end

  # 2026-10-28 — la carte est un ONGLET du projet : il porte le nom lu sur le
  # Designer et ouvre la carte dans un nouvel onglet du navigateur.
  test "l'onglet de la carte porte son nom lu et ouvre le Designer" do
    outil = @project.install_tool!(kind: "designer_map", creator: @user, url: "https://designer.semisto.org/maps/14")
    outil.store_designer_card!(CARTE)

    get project_path(@project, ancienne: 1)

    assert_response :success
    assert_select "a[data-testid=project-tab-#{outil.id}][href=?][target=_blank]", "https://designer.semisto.org/maps/14", text: /Flaya/
  end

  # Tant qu'on n'a rien pu lire, l'onglet reste une porte vers la carte.
  test "sans lecture, l'onglet reste une porte vers la carte" do
    outil = @project.install_tool!(kind: "designer_map", creator: @user, url: "https://designer.semisto.org/maps/14")

    get project_path(@project, ancienne: 1)

    assert_response :success
    assert_select "a[data-testid=project-tab-#{outil.id}][href=?]", "https://designer.semisto.org/maps/14"
  end

  # Changer l'URL oublie la carte d'avant : sinon la tuile montrerait un terrain
  # pour un autre.
  test "changer l'URL oublie la lecture précédente" do
    outil = @project.install_tool!(kind: "designer_map", creator: @user, url: "https://designer.semisto.org/maps/14")
    outil.store_designer_card!(CARTE)

    outil.update_instance({ "url" => "https://designer.semisto.org/maps/15" })

    assert_nil outil.reload.designer_card
    assert_equal 15, outil.designer_map_id
  end

  test "l'API installe une carte du Designer, et en refuse une sans URL" do
    jeton = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])

    post "/api/v1/projects/#{@project.id}/tools", params: { kind: "designer_map" },
         headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :unprocessable_content
    assert_equal "url_required", response.parsed_body.dig("error", "code")

    post "/api/v1/projects/#{@project.id}/tools",
         params: { kind: "designer_map", url: "https://designer.semisto.org/maps/14" },
         headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :created
    assert_equal "designer_map", response.parsed_body.dig("tool", "kind")
  end
end
