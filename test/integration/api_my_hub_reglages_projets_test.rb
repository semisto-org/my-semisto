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
    %w[projects templates list-templates].each do |ecran|
      get "#{BASE}/#{ecran}"
      assert_response :forbidden, ecran
    end
    post "/api/v1/hub_settings/projects/#{@ouvert.id}/archive", headers: MEME_ORIGINE
    assert_response :forbidden
    assert_equal "active", @ouvert.reload.status
  end

  test "la navigation mène aux écrans v2 des projets et des modèles" do
    get "#{BASE}/projects"
    entrees = corps["hub_reglages_projets"]["navigation"].flat_map { |g| g["entrees"] }.to_h { |e| [ e["cle"], e["url"] ] }
    assert_equal "/app/hub/settings/projects", entrees["projets"]
    assert_equal "/app/hub/settings/templates", entrees["modeles"]
    assert_equal "/app/hub/settings/list-templates", entrees["modeles_listes"]
  end

  test "Projets : ouverts, sur invitation, archivés ; jamais un modèle ni un autre hub" do
    ailleurs = @autre_hub.projects.create!(name: "Ailleurs", kind: "circle", creator: @admin, status: "active")
    get "#{BASE}/projects"
    assert_response :success
    p = corps["hub_reglages_projets"]
    ouverts = p["ouverts"].map { |x| x["id"] }
    invitation = p["invitation"].map { |x| x["id"] }
    archives = p["archives"].map { |x| x["id"] }
    assert_includes ouverts, @ouvert.id
    assert_includes invitation, @invite.id
    assert_includes archives, @archive.id
    tous = ouverts + invitation + archives
    assert_not_includes tous, @modele.id
    assert_not_includes tous, ailleurs.id
    ligne = p["ouverts"].find { |x| x["id"] == @ouvert.id }
    assert_equal [ @admin.display_name ], ligne["membres"].map { |m| m["nom"] }
    assert ligne["archivable"]
    assert_equal "/app/projects/#{@ouvert.id}/settings", ligne["reglages_url"]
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
    ailleurs = @autre_hub.projects.create!(name: "Ailleurs", kind: "circle", creator: @admin, status: "active", access: "invite_only")
    patch "/api/v1/hub_settings/projects/#{ailleurs.id}", params: { access: "all_access" }, headers: MEME_ORIGINE
    assert_response :not_found
    assert_equal "invite_only", ailleurs.reload.access
    post "/api/v1/hub_settings/projects/#{ailleurs.id}/archive", headers: MEME_ORIGINE
    assert_response :not_found
    ailleurs.update!(status: "archived")
    post "/api/v1/hub_settings/projects/#{ailleurs.id}/unarchive", headers: MEME_ORIGINE
    assert_response :not_found
    assert_equal "archived", ailleurs.reload.status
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

    etranger = Project.create_template!(hub: @autre_hub, name: "Ailleurs", creator: @admin)
    delete "/api/v1/hub_settings/templates/#{etranger.id}", headers: MEME_ORIGINE
    assert_response :not_found
    assert_equal "active", etranger.reload.status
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
    modeles = corps["hub_reglages_modeles_listes"]["modeles"]
    assert_equal [ "Plantation" ], modeles.map { |x| x["nom"] }
    assert_equal 2, modeles.first["taches"]
    assert_equal "Commander les plants | J-7\nPlanter | J", modeles.first["lignes"]
  end

  test "les liens des projets mènent aux pages React : réglages du projet et type de réunion, jamais la v1" do
    type = @hub.meeting_types.create!(name: "Comité (essai)")
    get "#{BASE}/projects"
    assert_response :success
    lignes = corps.dig("hub_reglages_projets", "ouverts") + corps.dig("hub_reglages_projets", "invitation")
    assert_equal "/app/projects/#{@ouvert.id}/settings", lignes.find { |x| x["id"] == @ouvert.id }["reglages_url"]
    assert_equal "/app/projects/#{@invite.id}", lignes.find { |x| x["id"] == @invite.id }["page"]

    get "#{BASE}/meeting-types"
    assert_response :success
    assert_equal "/app/meetings/types/#{type.id}", corps.dig("hub_reglages_types_reunion", "types").find { |x| x["id"] == type.id }["page"]
  end
end
