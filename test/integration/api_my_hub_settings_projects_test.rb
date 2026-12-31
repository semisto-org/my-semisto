require "test_helper"

# v2 (C6, partie B) : Projets du hub, Modèles de projet et Modèles de liste dans
# les Réglages en React. Les lectures sont neuves ; les gestes de « Projets du
# hub » aussi (réglages en un geste, archiver, désarchiver) ; la corbeille d'un
# modèle s'ajoute à l'API existante. Tout reste borné au hub : un objet d'un
# autre hub est un 404, jamais une écriture.
class ApiMyHubSettingsProjectsTest < ActionDispatch::IntegrationTest
  BASE = "/api/v1/my/hub/settings".freeze
  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    sign_in_as @admin
    post switch_hub_path(@hub)
    @open = @hub.projects.create!(name: "Verger partagé", kind: "circle", creator: @admin, status: "active", access: "all_access")
    @open.project_memberships.create!(user: @admin)
    @guest = @hub.projects.create!(name: "Haie nourricière", kind: "circle", creator: @admin, status: "active", access: "invite_only")
    @archive = @hub.projects.create!(name: "Ancien chantier", kind: "circle", creator: @admin, status: "archived")
    @template = Project.create_template!(hub: @hub, name: "Plantation type", creator: @admin)
  end

  def body = JSON.parse(response.body)

  test "un membre non admin : 403 sur chaque lecture et chaque geste" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    %w[projects templates list-templates].each do |screen|
      get "#{BASE}/#{screen}"
      assert_response :forbidden, screen
    end
    post "/api/v1/hub_settings/projects/#{@open.id}/archive", headers: SAME_ORIGIN
    assert_response :forbidden
    assert_equal "active", @open.reload.status
  end

  test "la navigation mène aux écrans v2 des projets et des modèles" do
    get "#{BASE}/projects"
    entries = body["hub_settings_projects"]["navigation"].flat_map { |g| g["entries"] }.to_h { |e| [ e["key"], e["url"] ] }
    assert_equal "/app/hub/settings/projects", entries["projets"]
    assert_equal "/app/hub/settings/templates", entries["modeles"]
    assert_equal "/app/hub/settings/list-templates", entries["modeles_listes"]
  end

  test "Projets : ouverts, sur invitation, archivés ; jamais un modèle ni un autre hub" do
    elsewhere = @other_hub.projects.create!(name: "Ailleurs", kind: "circle", creator: @admin, status: "active")
    get "#{BASE}/projects"
    assert_response :success
    p = body["hub_settings_projects"]
    open = p["opened"].map { |x| x["id"] }
    invitation = p["invitation"].map { |x| x["id"] }
    archives = p["archives"].map { |x| x["id"] }
    assert_includes open, @open.id
    assert_includes invitation, @guest.id
    assert_includes archives, @archive.id
    all = open + invitation + archives
    assert_not_includes all, @template.id
    assert_not_includes all, elsewhere.id
    row = p["opened"].find { |x| x["id"] == @open.id }
    assert_equal [ @admin.display_name ], row["members"].map { |m| m["name"] }
    assert row["archivable"]
    assert_equal "/app/projects/#{@open.id}/settings", row["settings_url"]
  end

  test "Projets : un réglage en un geste, l'accès, archiver puis désarchiver" do
    patch "/api/v1/hub_settings/projects/#{@guest.id}", params: { project: { access: "all_access", nova_watch: true } }, headers: SAME_ORIGIN
    assert_response :success
    assert_equal "all_access", @guest.reload.access
    assert @guest.nova_watch

    patch "/api/v1/hub_settings/projects/#{@guest.id}", params: { status: "trashed" }, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "nothing_to_update", body["error"]["code"]

    post "/api/v1/hub_settings/projects/#{@guest.id}/archive", headers: SAME_ORIGIN
    assert_response :success
    assert_equal "archived", @guest.reload.status
    post "/api/v1/hub_settings/projects/#{@guest.id}/unarchive", headers: SAME_ORIGIN
    assert_response :success
    assert_equal "active", @guest.reload.status
  end

  test "Projets : le QG ne s'archive pas et n'est pas mis en avant" do
    qg = @hub.projects.find_by(kind: "hq") || @hub.projects.create!(name: "QG", kind: "hq", creator: @admin, status: "active")
    post "/api/v1/hub_settings/projects/#{qg.id}/archive", headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "hq_protected", body["error"]["code"]
    patch "/api/v1/hub_settings/projects/#{qg.id}", params: { featured: true }, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "active", qg.reload.status
  end

  test "Projets : un projet d'un autre hub, ou un modèle, ne s'écrit pas d'ici" do
    elsewhere = @other_hub.projects.create!(name: "Ailleurs", kind: "circle", creator: @admin, status: "active", access: "invite_only")
    patch "/api/v1/hub_settings/projects/#{elsewhere.id}", params: { access: "all_access" }, headers: SAME_ORIGIN
    assert_response :not_found
    assert_equal "invite_only", elsewhere.reload.access
    post "/api/v1/hub_settings/projects/#{elsewhere.id}/archive", headers: SAME_ORIGIN
    assert_response :not_found
    elsewhere.update!(status: "archived")
    post "/api/v1/hub_settings/projects/#{elsewhere.id}/unarchive", headers: SAME_ORIGIN
    assert_response :not_found
    assert_equal "archived", elsewhere.reload.status
    post "/api/v1/hub_settings/projects/#{@template.id}/archive", headers: SAME_ORIGIN
    assert_response :not_found
  end

  test "Modèles de projet : actifs et archivés ; la corbeille, bornée au hub" do
    range = Project.create_template!(hub: @hub, name: "Formation type", creator: @admin)
    range.archive!
    get "#{BASE}/templates"
    assert_response :success
    m = body["hub_settings_templates"]
    assert_includes m["templates"].map { |x| x["name"] }, "Plantation type"
    assert_includes m["archives"].map { |x| x["name"] }, "Formation type"

    delete "/api/v1/hub_settings/templates/#{@template.id}", headers: SAME_ORIGIN
    assert_response :no_content
    assert_equal "trashed", @template.reload.status

    foreign = Project.create_template!(hub: @other_hub, name: "Ailleurs", creator: @admin)
    delete "/api/v1/hub_settings/templates/#{foreign.id}", headers: SAME_ORIGIN
    assert_response :not_found
    assert_equal "active", foreign.reload.status
    delete "/api/v1/hub_settings/templates/#{@open.id}", headers: SAME_ORIGIN
    assert_response :not_found
    assert_equal "active", @open.reload.status
  end

  test "Modèles de liste : les tâches en lignes, rien d'un autre hub" do
    t = @hub.todolist_templates.create!(name: "Plantation", description: "Les étapes", creator: @admin)
    t.replace_items_from_text!("Commander les plants | J-7\nPlanter | J")
    @other_hub.todolist_templates.create!(name: "Ailleurs", creator: @admin)
    get "#{BASE}/list-templates"
    assert_response :success
    templates = body["hub_settings_list_templates"]["templates"]
    assert_equal [ "Plantation" ], templates.map { |x| x["name"] }
    assert_equal 2, templates.first["tasks"]
    assert_equal "Commander les plants | J-7\nPlanter | J", templates.first["rows"]
  end

  test "les liens des projets mènent aux pages React : réglages du projet et type de réunion, jamais la v1" do
    type = @hub.meeting_types.create!(name: "Comité (essai)")
    get "#{BASE}/projects"
    assert_response :success
    rows = body.dig("hub_settings_projects", "opened") + body.dig("hub_settings_projects", "invitation")
    assert_equal "/app/projects/#{@open.id}/settings", rows.find { |x| x["id"] == @open.id }["settings_url"]
    assert_equal "/app/projects/#{@guest.id}", rows.find { |x| x["id"] == @guest.id }["page"]

    get "#{BASE}/meeting-types"
    assert_response :success
    assert_equal "/app/meetings/types/#{type.id}", body.dig("hub_settings_meeting_types", "types").find { |x| x["id"] == type.id }["page"]
  end
end
