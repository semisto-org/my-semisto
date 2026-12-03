require "test_helper"

# v2 : « Réassigner le travail de quelqu'un » en React
# (`/api/v1/my/hub/settings/reassign`), le jumeau de l'écran v1
# `HubSettings::ReassignmentsController`. Ce que ce banc gèle :
# - admins du hub seulement ; tout se lit dans le hub courant ;
# - le décompte AVANT d'agir, borné à un projet si on le demande ;
# - les trois gestes de `MassReassignment`, et ses refus en 422 nommé ;
# - un geste de l'écran : refusé à un jeton Bearer (même d'un admin) et depuis
#   une autre origine. La révocation d'un jeton API aussi.
# Personnes fictives.
class ApiMyHubSettingsReassignTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/hub/settings/reassign".freeze
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)
    @leaving = users(:two)
    @hub = hubs(:wallonie)
    Membership.find_by(user: @admin, hub: @hub).update!(role: "admin")
    @leaving.update!(first_name: "Léa", last_name: "Exemple")
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @admin)
    @other_project = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @admin)
    @todo = todo_in(@project, "Tailler les pommiers")
    @todo_elsewhere = todo_in(@other_project, "Rempoter")
    @card = card_in(@project, "Réparer la serre")
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  def body = JSON.parse(response.body)
  def page = body["hub_reassignment"]

  test "the screen: people, projects, the three gestures; a person chosen, what it would touch, counted first" do
    get URL
    assert_response :success
    assert_includes page["people"].map { _1["name"] }, "Léa Exemple"
    assert_includes page["projects"].map { _1["name"] }, "Verger"
    assert_equal %w[reassign unassign add], page["actions"].map { _1["key"] }
    assert_equal "Transférer à quelqu'un d'autre", page["actions"].first["label"]
    assert_nil page["counts"]
    entries = page["navigation"].flat_map { _1["entrees"] }.to_h { [ _1["cle"], _1["url"] ] }
    assert_equal "/app/hub/settings/reassign", entries["reaffecter"]

    get URL, params: { person_id: @leaving.id }
    assert_equal [ 2, 1, 3 ], page["counts"].values_at("todos", "cards", "total")
    assert_equal "2 tâche(s) et 1 carte(s) sont assignées à Léa Exemple dans tous ses projets.", page["counts"]["text"]

    get URL, params: { person_id: @leaving.id, project_id: @other_project.id }
    assert_equal [ 1, 0, 1 ], page["counts"].values_at("todos", "cards", "total")
    assert_equal @other_project.id, page["project_id"]
  end

  test "transfer, bounded to a project: the work moves, the rest stays, the v1 sentence comes back" do
    post URL, params: { person_id: @leaving.id, project_id: @project.id, mass_action: "reassign", target_id: @admin.id }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal 2, page["touched"]
    assert_equal "2 élément(s) mis à jour pour Léa Exemple.", page["message"]
    assert_equal 0, page["counts"]["total"], "the count after the gesture"
    assert_equal [ @admin ], @todo.recordable.reload.assignees
    assert_equal [ @admin ], @card.recordable.reload.assignees
    assert_equal [ @leaving ], @todo_elsewhere.recordable.reload.assignees
  end

  test "free and add: the two other gestures of MassReassignment" do
    post URL, params: { person_id: @leaving.id, mass_action: "add", target_id: @admin.id }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal [ @admin, @leaving ].sort_by(&:id), @todo.recordable.reload.assignees.sort_by(&:id)

    post URL, params: { person_id: @leaving.id, mass_action: "unassign" }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal [ @admin ], @todo.recordable.reload.assignees
  end

  test "what the model refuses is a named 422, and nothing moves" do
    stranger = User.create!(email_address: "sam.ailleurs@exemple.org", password: "password")
    [ { mass_action: "reassign" }, { mass_action: "reassign", target_id: @leaving.id }, { mass_action: "explode", target_id: @admin.id },
      { mass_action: "reassign", target_id: stranger.id } ].each do |extra|
      post URL, params: { person_id: @leaving.id }.merge(extra), headers: ORIGIN, as: :json
      assert_response :unprocessable_content, extra.inspect
      assert_equal [ "invalid_reassignment", "Il manque une information pour appliquer ce changement." ], body["error"].values_at("code", "message")
    end
    post URL, params: { mass_action: "unassign" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content, "no person"
    assert_equal [ @leaving ], @todo.recordable.reload.assignees
  end

  test "a project or a person of another hub is not found: nothing is counted or moved there" do
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Hort", kind: "circle", creator: @admin)
    get URL, params: { person_id: @leaving.id, project_id: elsewhere.id }
    assert_nil page["project_id"]
    outsider = User.create!(email_address: "ali.ailleurs@exemple.org", password: "password")
    get URL, params: { person_id: outsider.id }
    assert_nil page["counts"]
  end

  test "hub admins only" do
    sign_in_as @leaving
    post switch_hub_path(@hub)
    get URL
    assert_response :forbidden
    post URL, params: { person_id: @admin.id, mass_action: "unassign" }, headers: ORIGIN, as: :json
    assert_response :forbidden
    assert_equal [ @leaving ], @todo.recordable.reload.assignees
  end

  test "writes are gestures of the screen: a Bearer token reads but neither reassigns nor revokes; another origin is refused" do
    token = ApiToken.create!(user: @admin, hub: @hub, name: "essai", scopes: [ "projecto" ])
    bearer = { "Authorization" => "Bearer #{token.raw_token}" }
    get URL, headers: bearer
    assert_response :success
    post URL, params: { person_id: @leaving.id, mass_action: "unassign" }, headers: bearer, as: :json
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
    other = ApiToken.create!(user: @admin, hub: @hub, name: "autre")
    delete "/api/v1/my/hub/settings/api_tokens/#{other.id}", headers: bearer
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
    assert_nil other.reload.revoked_at

    post URL, params: { person_id: @leaving.id, mass_action: "unassign" }, headers: { "Origin" => "https://ailleurs.exemple.org" }, as: :json
    assert_response :forbidden
    assert_equal [ @leaving ], @todo.recordable.reload.assignees
  end

  private

  def todo_in(project, title)
    todoset = project.tools.find_by(kind: "todoset")&.root_recording ||
              project.install_tool!(kind: "todoset", name: "À faire", creator: @admin).root_recording
    list = todoset.children.where(recordable_type: "Todolist").first ||
           Recording.compose!(bucket: project, creator: @admin, parent: todoset, recordable: Todolist.new, title: "Liste")
    recording = Recording.compose!(bucket: project, creator: @admin, parent: list, recordable: Todo.new, title: title)
    recording.recordable.assignees << @leaving
    recording
  end

  def card_in(project, title)
    table = project.tools.find_by(kind: "card_table")&.root_recording ||
            project.install_tool!(kind: "card_table", name: "Tableau", creator: @admin).root_recording
    column = table.children.where(recordable_type: "CardColumn").first
    recording = Recording.compose!(bucket: project, creator: @admin, parent: column, recordable: Card.new, title: title)
    recording.recordable.assignees << @leaving
    recording
  end
end
