require "test_helper"

# La page d'un MODÈLE de projet par l'API (`GET /hub_settings/templates/:id`) et les gestes qui
# le construisent. Règles : admins du hub seulement, hub-scopé (le modèle d'un autre hub et un
# projet ordinaire sont des 404), et un modèle ne devient JAMAIS un projet ordinaire (listes,
# recherche) du seul fait d'avoir sa page.
class ApiProjectTemplateTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    @admin = users(:one)
    @member = users(:two)
    @auth = bearer(@admin, @hub)
    @auth_member = bearer(@member, @hub)

    @template = Project.create_template!(hub: @hub, name: "Plantation type", creator: @admin)
    @template.update!(description: "<p>Les étapes d'une plantation.</p>")
    @template.install_tool!(kind: "todoset", creator: @admin)
    @todoset = @template.tools.find_by(kind: "todoset").root_recording
  end

  def bearer(user, hub)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: hub, name: "modele-#{SecureRandom.hex(3)}").raw_token}" }
  end

  def json = JSON.parse(response.body)
  def project_ids = (json.is_a?(Hash) ? json["projects"] : json).map { _1["id"] }

  test "la page d'un modèle donne nom, description, outils, listes et tâches" do
    list = Todolist.add_to!(@todoset, creator: @admin, title: "Avant")
    TodoComposer.add!(list, creator: @admin, attrs: { title: "Commander les plants" })

    get "/api/v1/hub_settings/templates/#{@template.id}", headers: @auth
    assert_response :success
    t = json["template"]
    assert_equal "Plantation type", t["name"]
    assert_match "Les étapes d'une plantation.", t["description_html"]
    assert_equal @todoset.id, t["todoset_id"]
    assert_includes t["tools"].map { _1["kind"] }, "todoset"
    assert_equal [ "Avant" ], t["lists"].map { _1["title"] }
    assert_equal [ "Commander les plants" ], t["lists"].first["todos"].map { _1["title"] }
  end

  test "un simple membre du hub est refusé" do
    get "/api/v1/hub_settings/templates/#{@template.id}", headers: @auth_member
    assert_response :forbidden
  end

  test "le modèle d'un autre hub, un projet ordinaire et un id inconnu sont des 404" do
    foreign = Project.create_template!(hub: @other_hub, name: "Ailleurs", creator: @admin)
    ordinary = Project.create!(hub: @hub, name: "Pas un modèle", kind: "circle", creator: @admin)
    [ foreign.id, ordinary.id, 0 ].each do |id|
      get "/api/v1/hub_settings/templates/#{id}", headers: @auth
      assert_response :not_found, id.to_s
    end
  end

  test "construire un modèle : description, liste, tâche, par les portes du contenu" do
    patch "/api/v1/hub_settings/templates/#{@template.id}", headers: @auth, params: { description: "<p>Nouvelle description</p>" }, as: :json
    assert_response :success
    assert_match "Nouvelle description", @template.reload.description.to_plain_text

    post "/api/v1/todosets/#{@todoset.id}/todolists", headers: @auth, params: { title: "Pendant" }, as: :json
    assert_response :created
    list_id = @todoset.children.where(recordable_type: "Todolist").order(:id).last.id

    post "/api/v1/todolists/#{list_id}/todos", headers: @auth, params: { title: "Planter" }, as: :json
    assert_response :created

    get "/api/v1/hub_settings/templates/#{@template.id}", headers: @auth
    assert_equal [ [ "Pendant", [ "Planter" ] ] ], json.dig("template", "lists").map { [ _1["title"], _1["todos"].map { |x| x["title"] } ] }
  end

  test "renommer sans nom ni description est un refus ; le nom seul ne touche pas la description" do
    patch "/api/v1/hub_settings/templates/#{@template.id}", headers: @auth, params: {}, as: :json
    assert_response :unprocessable_content

    patch "/api/v1/hub_settings/templates/#{@template.id}", headers: @auth, params: { name: "Plantation d'automne" }, as: :json
    assert_response :success
    assert_equal "Plantation d'automne", @template.reload.name
    assert_match "Les étapes d'une plantation.", @template.description.to_plain_text
  end

  test "un simple membre ne construit pas le modèle" do
    post "/api/v1/todosets/#{@todoset.id}/todolists", headers: @auth_member, params: { title: "Pirate" }, as: :json
    assert_includes [ 403, 404 ], response.status
    assert_equal 0, @todoset.children.where(recordable_type: "Todolist").count
  end

  test "la page d'un modèle ne fait pas du modèle un projet ordinaire" do
    get "/api/v1/projects", headers: @auth
    assert_response :success
    assert_not_includes project_ids, @template.id

    get "/api/v1/hub_settings/templates/#{@template.id}", headers: @auth
    assert_response :success

    get "/api/v1/projects", headers: @auth
    assert_not_includes project_ids, @template.id
  end

  test "l'écran des Réglages pointe la page React du modèle" do
    get "/api/v1/my/hub/settings/templates", headers: @auth
    assert_response :success
    row = json.dig("hub_settings_templates", "templates").find { _1["id"] == @template.id }
    assert_equal "/app/hub/settings/templates/#{@template.id}", row["page"]
  end
end
