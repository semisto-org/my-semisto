require "test_helper"

# v2, « Réglages du projet » (GET /api/v1/my/projects/:id/settings) et les
# gestes que l'écran envoie, avec les règles de la v1 :
# - l'écran est un réglage : admin du projet ou du hub (`manageable_by?`) ;
#   un « Membre », ou un membre du hub sur un projet ouvert à tous, 403 ;
# - nom, description, accès, archiver et désarchiver par PATCH /projects/:id ;
# - les onglets s'affichent ou se masquent par PATCH /projects/:id/tools/:tool_id ;
# - jeter : admin du hub seulement, jamais le QG ;
# - un projet d'un hub dont je ne suis pas membre : 404.
class ApiMyProjectSettingsTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @projet = projet("Verger", role: "admin")
    sign_in_as @moi
  end

  def projet(nom, role: nil, hub: @hub, **attrs)
    Current.set(user: @autre, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, **attrs)
      p.project_memberships.find_or_create_by!(user: @autre)
      p.project_memberships.find_or_create_by!(user: @moi).update!(role: role) if role
      %w[message_board todoset vault schedule].each { |k| p.install_tool!(kind: k, creator: @autre) }
      p
    end
  end

  def lire(p)
    get "/api/v1/my/projects/#{p.id}/settings"
    JSON.parse(response.body)
  end

  def ecrire(verbe, chemin, params = {})
    send(verbe, "/api/v1#{chemin}", params: params, headers: ORIGINE.merge("X-Hub-Id" => @hub.id.to_s), as: :json)
  end

  test "un admin du projet lit ses réglages : nom, description, accès, onglets sans le calendrier" do
    @projet.update!(description: "<p>Un <strong>verger</strong> haute tige.</p>", access: "invite_only")
    corps = lire(@projet)
    assert_response :success
    r = corps["project_settings"]
    assert_equal "Verger", r["projet"]["name"]
    assert_equal "invite_only", r["projet"]["access"]
    assert r["projet"]["description_editable"]
    assert_includes r["projet"]["description_html"], "<strong>verger</strong>"
    assert_equal %w[message_board todoset vault], r["outils"].map { _1["kind"] }
    assert(r["outils"].all? { _1["enabled"] })
    assert r["peut_archiver"]
    assert_not r["peut_jeter"], "jeter est un geste d'admin du hub"
    assert_equal 30, r["corbeille_jours"]
  end

  test "un Membre du projet, ou un membre du hub sur un projet ouvert à tous : 403" do
    membre = projet("Haie", role: "member")
    lire(membre)
    assert_response :forbidden
    assert_equal "project_admins_only", JSON.parse(response.body).dig("error", "code")

    ouvert = projet("Ouvert", access: "all_access")
    lire(ouvert)
    assert_response :forbidden

    ecrire(:patch, "/projects/#{ouvert.id}", access: "invite_only")
    assert_response :forbidden
    assert_equal "all_access", ouvert.reload.access
  end

  test "un admin du hub règle tout projet, et peut le jeter ; jamais le QG" do
    memberships(:one_wallonie).update_column(:role, "admin")
    ouvert = projet("Ouvert", access: "all_access")
    r = lire(ouvert)["project_settings"]
    assert r["peut_jeter"]

    ecrire(:post, "/projects/#{ouvert.id}/trash")
    assert_response :no_content
    assert_equal "trashed", ouvert.reload.status

    hq = @hub.ensure_hq!(@moi)
    r = lire(hq)["project_settings"]
    assert_not r["peut_archiver"]
    assert_not r["peut_jeter"]
    ecrire(:post, "/projects/#{hq.id}/trash")
    assert_response :unprocessable_content

    # Le QG reste ouvert à tout le hub : le demander sur invitation est un refus
    # nommé, pas un 200 que le modèle aurait défait en silence.
    ecrire(:patch, "/projects/#{hq.id}", access: "invite_only")
    assert_response :unprocessable_content
    assert_equal "hq_access_fixed", JSON.parse(response.body).dig("error", "code")
    assert_equal "all_access", hq.reload.access
    ecrire(:patch, "/projects/#{hq.id}", access: "all_access", name: hq.name)
    assert_response :success
  end

  test "un admin du projet qui n'est pas admin du hub ne jette pas" do
    ecrire(:post, "/projects/#{@projet.id}/trash")
    assert_response :forbidden
    assert_equal "active", @projet.reload.status
  end

  test "nom, description, accès, archiver puis désarchiver : les gestes de l'écran" do
    ecrire(:patch, "/projects/#{@projet.id}", name: "Verger du Nord", description: "<p>Plantation en <em>mars</em>.</p>")
    assert_response :success
    assert_equal "Verger du Nord", @projet.reload.name
    assert_includes @projet.description.body.to_html, "<em>mars</em>"

    ecrire(:patch, "/projects/#{@projet.id}", access: "all_access")
    assert_equal "all_access", @projet.reload.access

    ecrire(:patch, "/projects/#{@projet.id}", status: "archived")
    assert_response :success
    assert_equal "archived", @projet.reload.status
    assert lire(@projet)["project_settings"]["projet"]["archived"]

    ecrire(:patch, "/projects/#{@projet.id}", status: "active")
    assert_response :success
    assert_equal "active", @projet.reload.status
  end

  test "masquer puis réafficher un onglet" do
    outil = @projet.tools.find_by!(kind: "vault")
    ecrire(:patch, "/projects/#{@projet.id}/tools/#{outil.id}", enabled: false)
    assert_response :success
    assert_not outil.reload.enabled
    assert_not lire(@projet)["project_settings"]["outils"].find { _1["id"] == outil.id }["enabled"]

    ecrire(:patch, "/projects/#{@projet.id}/tools/#{outil.id}", enabled: true)
    assert outil.reload.enabled
  end

  test "l'accueil dit si les réglages s'ouvrent" do
    get "/api/v1/my/projects/#{@projet.id}/home"
    assert JSON.parse(response.body).dig("project_home", "projet", "gerer")
    membre = projet("Haie", role: "member")
    get "/api/v1/my/projects/#{membre.id}/home"
    assert_not JSON.parse(response.body).dig("project_home", "projet", "gerer")
  end

  test "un projet d'un autre hub : 404 ; sans session : 401" do
    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Catalan", kind: "circle", creator: @autre)
    memberships(:one_catalunya).delete
    lire(ailleurs)
    assert_response :not_found
    sign_out
    lire(@projet)
    assert_response :unauthorized
  end
end
