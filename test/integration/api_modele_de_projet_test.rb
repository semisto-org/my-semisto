require "test_helper"

# La page d'un MODÈLE de projet par l'API (`GET /hub_settings/templates/:id`) et les gestes qui
# le construisent. Règles : admins du hub seulement, hub-scopé (le modèle d'un autre hub et un
# projet ordinaire sont des 404), et un modèle ne devient JAMAIS un projet ordinaire (listes,
# recherche) du seul fait d'avoir sa page.
class ApiModeleDeProjetTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    @admin = users(:one)
    @membre = users(:two)
    @auth = bearer(@admin, @hub)
    @auth_membre = bearer(@membre, @hub)

    @modele = Project.create_template!(hub: @hub, name: "Plantation type", creator: @admin)
    @modele.update!(description: "<p>Les étapes d'une plantation.</p>")
    @modele.install_tool!(kind: "todoset", creator: @admin)
    @todoset = @modele.tools.find_by(kind: "todoset").root_recording
  end

  def bearer(user, hub)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: hub, name: "modele-#{SecureRandom.hex(3)}").raw_token}" }
  end

  def json = JSON.parse(response.body)
  def ids_des_projets = (json.is_a?(Hash) ? json["projects"] : json).map { _1["id"] }

  test "la page d'un modèle donne nom, description, outils, listes et tâches" do
    liste = Todolist.add_to!(@todoset, creator: @admin, title: "Avant")
    TodoComposer.add!(liste, creator: @admin, attrs: { title: "Commander les plants" })

    get "/api/v1/hub_settings/templates/#{@modele.id}", headers: @auth
    assert_response :success
    t = json["template"]
    assert_equal "Plantation type", t["name"]
    assert_match "Les étapes d'une plantation.", t["description_html"]
    assert_equal @todoset.id, t["todoset_id"]
    assert_includes t["tools"].map { _1["kind"] }, "todoset"
    assert_equal [ "Avant" ], t["listes"].map { _1["title"] }
    assert_equal [ "Commander les plants" ], t["listes"].first["todos"].map { _1["title"] }
  end

  test "un simple membre du hub est refusé" do
    get "/api/v1/hub_settings/templates/#{@modele.id}", headers: @auth_membre
    assert_response :forbidden
  end

  test "le modèle d'un autre hub, un projet ordinaire et un id inconnu sont des 404" do
    etranger = Project.create_template!(hub: @autre_hub, name: "Ailleurs", creator: @admin)
    ordinaire = Project.create!(hub: @hub, name: "Pas un modèle", kind: "circle", creator: @admin)
    [ etranger.id, ordinaire.id, 0 ].each do |id|
      get "/api/v1/hub_settings/templates/#{id}", headers: @auth
      assert_response :not_found, id.to_s
    end
  end

  test "construire un modèle : description, liste, tâche, par les portes du contenu" do
    patch "/api/v1/hub_settings/templates/#{@modele.id}", headers: @auth, params: { description: "<p>Nouvelle description</p>" }, as: :json
    assert_response :success
    assert_match "Nouvelle description", @modele.reload.description.to_plain_text

    post "/api/v1/todosets/#{@todoset.id}/todolists", headers: @auth, params: { title: "Pendant" }, as: :json
    assert_response :created
    liste_id = @todoset.children.where(recordable_type: "Todolist").order(:id).last.id

    post "/api/v1/todolists/#{liste_id}/todos", headers: @auth, params: { title: "Planter" }, as: :json
    assert_response :created

    get "/api/v1/hub_settings/templates/#{@modele.id}", headers: @auth
    assert_equal [ [ "Pendant", [ "Planter" ] ] ], json.dig("template", "listes").map { [ _1["title"], _1["todos"].map { |x| x["title"] } ] }
  end

  test "renommer sans nom ni description est un refus ; le nom seul ne touche pas la description" do
    patch "/api/v1/hub_settings/templates/#{@modele.id}", headers: @auth, params: {}, as: :json
    assert_response :unprocessable_content

    patch "/api/v1/hub_settings/templates/#{@modele.id}", headers: @auth, params: { name: "Plantation d'automne" }, as: :json
    assert_response :success
    assert_equal "Plantation d'automne", @modele.reload.name
    assert_match "Les étapes d'une plantation.", @modele.description.to_plain_text
  end

  test "un simple membre ne construit pas le modèle" do
    post "/api/v1/todosets/#{@todoset.id}/todolists", headers: @auth_membre, params: { title: "Pirate" }, as: :json
    assert_includes [ 403, 404 ], response.status
    assert_equal 0, @todoset.children.where(recordable_type: "Todolist").count
  end

  test "la page d'un modèle ne fait pas du modèle un projet ordinaire" do
    get "/api/v1/projects", headers: @auth
    assert_response :success
    assert_not_includes ids_des_projets, @modele.id

    get "/api/v1/projects/#{@modele.id}", headers: @auth
    assert_response :not_found

    get "/api/v1/hub_settings/templates/#{@modele.id}", headers: @auth
    assert_response :success

    get "/api/v1/projects", headers: @auth
    assert_not_includes ids_des_projets, @modele.id
  end

  test "l'écran des Réglages pointe la page React du modèle" do
    get "/api/v1/my/hub/reglages/modeles", headers: @auth
    assert_response :success
    ligne = json.dig("hub_reglages_modeles", "modeles").find { _1["id"] == @modele.id }
    assert_equal "/app/hub/reglages/modeles/#{@modele.id}", ligne["page"]
  end
end
