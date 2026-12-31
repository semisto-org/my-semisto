require "test_helper"

# v2 (C6, partie B) : Projets du hub, Modèles de projet et Modèles de liste dans
# les Réglages en React. Les lectures sont neuves ; les gestes de « Projets du
# hub » aussi (réglages en un geste, archiver, désarchiver) ; la corbeille d'un
# modèle s'ajoute à l'API existante. Tout reste borné au hub : un objet d'un
# autre hub est un 404, jamais une écriture.
class ApiMyHubReglagesProjetsTest < ActionDispatch::IntegrationTest
  BASE = "/api/v1/my/hub/settings".freeze
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    sign_in_as @admin
    post switch_hub_path(@hub)
    @ouvert = @hub.projects.create!(name: "Verger partagé", kind: "circle", creator: @admin, status: "active", access: "all_access")
    @ouvert.project_memberships.create!(user: @admin)
    @invite = @hub.projects.create!(name: "Haie nourricière", kind: "circle", creator: @admin, status: "active", access: "invite_only")
    @archive = @hub.projects.create!(name: "Ancien chantier", kind: "circle", creator: @admin, status: "archived")
    @modele = Project.create_template!(hub: @hub, name: "Plantation type", creator: @admin)
  end

  def corps = JSON.parse(response.body)

  test "un membre non admin : 403 sur chaque lecture et chaque geste" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    %w[projects templates list-templates].each do |screen|
      get "#{BASE}/#{screen}"
      assert_response :forbidden, screen
    end
    post "/api/v1/hub_settings/projects/#{@ouvert.id}/archive", headers: MEME_ORIGINE
    assert_response :forbidden
    assert_equal "active", @ouvert.reload.status
  end

  test "la navigation mène aux écrans v2 des projets et des modèles" do
    get "#{BASE}/projects"
    entries = corps["hub_reglages_projets"]["navigation"].flat_map { |g| g["entrees"] }.to_h { |e| [ e["cle"], e["url"] ] }
    assert_equal "/app/hub/settings/projects", entries["projets"]
    assert_equal "/app/hub/settings/templates", entries["modeles"]
    assert_equal "/app/hub/settings/list-templates", entries["modeles_listes"]
  end

  test "Projets : ouverts, sur invitation, archivés ; jamais un modèle ni un autre hub" do
    elsewhere = @autre_hub.projects.create!(name: "Ailleurs", kind: "circle", creator: @admin, status: "active")
    get "#{BASE}/projects"
    assert_response :success
    p = corps["hub_reglages_projets"]
    open = p["ouverts"].map { |x| x["id"] }
    invitation = p["invitation"].map { |x| x["id"] }
    archives = p["archives"].map { |x| x["id"] }
    assert_includes open, @ouvert.id
    assert_includes invitation, @invite.id
    assert_includes archives, @archive.id
    all = open + invitation + archives
    assert_not_includes all, @modele.id
    assert_not_includes all, elsewhere.id
    row = p["ouverts"].find { |x| x["id"] == @ouvert.id }
    assert_equal [ @admin.display_name ], row["membres"].map { |m| m["nom"] }
    assert row["archivable"]
    assert_equal "/app/projects/#{@ouvert.id}/settings", row["reglages_url"]
  end

  test "Projets : un réglage en un geste, l'accès, archiver puis désarchiver" do
    patch "/api/v1/hub_settings/projects/#{@invite.id}", params: { project: { access: "all_access", nova_watch: true } }, headers: MEME_ORIGINE
    assert_response :success
    assert_equal "all_access", @invite.reload.access
    assert @invite.nova_watch

    patch "/api/v1/hub_settings/projects/#{@invite.id}", params: { status: "trashed" }, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "nothing_to_update", corps["error"]["code"]

    post "/api/v1/hub_settings/projects/#{@invite.id}/archive", headers: MEME_ORIGINE
    assert_response :success
    assert_equal "archived", @invite.reload.status
    post "/api/v1/hub_settings/projects/#{@invite.id}/unarchive", headers: MEME_ORIGINE
    assert_response :success
    assert_equal "active", @invite.reload.status
  end

  test "Projets : le QG ne s'archive pas et n'est pas mis en avant" do
    qg = @hub.projects.find_by(kind: "hq") || @hub.projects.create!(name: "QG", kind: "hq", creator: @admin, status: "active")
    post "/api/v1/hub_settings/projects/#{qg.id}/archive", headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "hq_protected", corps["error"]["code"]
    patch "/api/v1/hub_settings/projects/#{qg.id}", params: { featured: true }, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "active", qg.reload.status
  end

  test "Projets : un projet d'un autre hub, ou un modèle, ne s'écrit pas d'ici" do
    elsewhere = @autre_hub.projects.create!(name: "Ailleurs", kind: "circle", creator: @admin, status: "active", access: "invite_only")
    patch "/api/v1/hub_settings/projects/#{elsewhere.id}", params: { access: "all_access" }, headers: MEME_ORIGINE
    assert_response :not_found
    assert_equal "invite_only", elsewhere.reload.access
    post "/api/v1/hub_settings/projects/#{elsewhere.id}/archive", headers: MEME_ORIGINE
    assert_response :not_found
    elsewhere.update!(status: "archived")
    post "/api/v1/hub_settings/projects/#{elsewhere.id}/unarchive", headers: MEME_ORIGINE
    assert_response :not_found
    assert_equal "archived", elsewhere.reload.status
    post "/api/v1/hub_settings/projects/#{@modele.id}/archive", headers: MEME_ORIGINE
    assert_response :not_found
  end

  test "Modèles de projet : actifs et archivés ; la corbeille, bornée au hub" do
    range = Project.create_template!(hub: @hub, name: "Formation type", creator: @admin)
    range.archive!
    get "#{BASE}/templates"
    assert_response :success
    m = corps["hub_reglages_modeles"]
    assert_includes m["modeles"].map { |x| x["nom"] }, "Plantation type"
    assert_includes m["archives"].map { |x| x["nom"] }, "Formation type"

    delete "/api/v1/hub_settings/templates/#{@modele.id}", headers: MEME_ORIGINE
    assert_response :no_content
    assert_equal "trashed", @modele.reload.status

    foreign = Project.create_template!(hub: @autre_hub, name: "Ailleurs", creator: @admin)
    delete "/api/v1/hub_settings/templates/#{foreign.id}", headers: MEME_ORIGINE
    assert_response :not_found
    assert_equal "active", foreign.reload.status
    delete "/api/v1/hub_settings/templates/#{@ouvert.id}", headers: MEME_ORIGINE
    assert_response :not_found
    assert_equal "active", @ouvert.reload.status
  end

  test "Modèles de liste : les tâches en lignes, rien d'un autre hub" do
    t = @hub.todolist_templates.create!(name: "Plantation", description: "Les étapes", creator: @admin)
    t.replace_items_from_text!("Commander les plants | J-7\nPlanter | J")
    @autre_hub.todolist_templates.create!(name: "Ailleurs", creator: @admin)
    get "#{BASE}/list-templates"
    assert_response :success
    templates = corps["hub_reglages_modeles_listes"]["modeles"]
    assert_equal [ "Plantation" ], templates.map { |x| x["nom"] }
    assert_equal 2, templates.first["taches"]
    assert_equal "Commander les plants | J-7\nPlanter | J", templates.first["lignes"]
  end

  test "les liens des projets mènent aux pages React : réglages du projet et type de réunion, jamais la v1" do
    type = @hub.meeting_types.create!(name: "Comité (essai)")
    get "#{BASE}/projects"
    assert_response :success
    rows = corps.dig("hub_reglages_projets", "ouverts") + corps.dig("hub_reglages_projets", "invitation")
    assert_equal "/app/projects/#{@ouvert.id}/settings", rows.find { |x| x["id"] == @ouvert.id }["reglages_url"]
    assert_equal "/app/projects/#{@invite.id}", rows.find { |x| x["id"] == @invite.id }["page"]

    get "#{BASE}/meeting-types"
    assert_response :success
    assert_equal "/app/meetings/types/#{type.id}", corps.dig("hub_reglages_types_reunion", "types").find { |x| x["id"] == type.id }["page"]
  end
end
