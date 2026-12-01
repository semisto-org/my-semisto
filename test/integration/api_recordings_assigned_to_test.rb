require "test_helper"

# « Mes tâches » par l'API : le filtre `assigned_to` sur l'index des recordings, et
# la sérialisation d'un Todo assez riche pour bâtir une liste de tâches sans second
# appel (échéance, complétion, assignés).
class ApiRecordingsAssignedToTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_user = users(:two)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    @project = Project.create!(hub: @hub, name: "P", kind: "circle", creator: @user)
    @todoset = Recording.compose!(bucket: @project, creator: @user, recordable: Todoset.new, title: "Tâches")
    @todolist = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                   recordable: Todolist.new, title: "Liste")

    @mine = compose_todo("À moi", due_on: Date.new(2026, 7, 20), assignees: [ @user ])
    @theirs = compose_todo("À l'autre", assignees: [ @other_user ])
    @unassigned = compose_todo("Sans assigné")
  end

  test "filters the recordings by assignee" do
    get "/api/v1/recordings", params: { assigned_to: @user.id }, headers: @auth
    assert_response :success
    ids = JSON.parse(response.body)["recordings"].map { |r| r["id"] }
    assert_equal [ @mine.id ], ids
  end

  test "the assigned_to filter combines with type and project_id" do
    get "/api/v1/recordings", params: { type: "Todo", project_id: @project.id, assigned_to: @user.id }, headers: @auth
    assert_response :success
    assert_equal [ @mine.id ], JSON.parse(response.body)["recordings"].map { |r| r["id"] }

    other_project = Project.create!(hub: @hub, name: "Autre", kind: "circle", creator: @user)
    get "/api/v1/recordings", params: { project_id: other_project.id, assigned_to: @user.id }, headers: @auth
    assert_response :success
    assert_empty JSON.parse(response.body)["recordings"]
  end

  test "the existing filters still work without assigned_to" do
    get "/api/v1/recordings", params: { type: "Todo" }, headers: @auth
    assert_response :success
    ids = JSON.parse(response.body)["recordings"].map { |r| r["id"] }
    assert_equal [ @mine.id, @theirs.id, @unassigned.id ].sort, ids.sort
  end

  # Contrat documenté : la combinaison se contredit, on refuse au lieu de renvoyer
  # une liste vide qui passerait pour « rien à faire ».
  test "assigned_to with a non-Todo type returns 422" do
    get "/api/v1/recordings", params: { type: "Message", assigned_to: @user.id }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "assigned_to_todo_only", JSON.parse(response.body).dig("error", "code")
  end

  test "hub isolation: an assignment in another hub is invisible" do
    other_hub = hubs(:catalunya)
    other_project = Project.create!(hub: other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    other_set = Recording.compose!(bucket: other_project, creator: @user, recordable: Todoset.new, title: "T")
    foreign = Recording.compose!(bucket: other_project, creator: @user, parent: other_set,
                                 recordable: Todo.new, title: "Tâche d'un autre hub")
    TodoAssignment.create!(todo: foreign.recordable, user: @user)

    get "/api/v1/recordings", params: { assigned_to: @user.id }, headers: @auth
    assert_response :success
    ids = JSON.parse(response.body)["recordings"].map { |r| r["id"] }
    assert_equal [ @mine.id ], ids
    assert_not_includes ids, foreign.id
  end

  test "a Todo recording exposes its due date, completion state and assignees" do
    get "/api/v1/recordings", params: { assigned_to: @user.id }, headers: @auth
    todo = JSON.parse(response.body)["recordings"].first["todo"]

    assert_equal "2026-07-20", todo["due_on"]
    assert_equal false, todo["completed"]
    assert_nil todo["completed_at"]
    # #1063 — `name` reste le nom complet ; les deux moitiés sont AJOUTÉES.
    assert_equal [ { "id" => @user.id, "name" => @user.full_name,
                     "first_name" => @user.first_name, "last_name" => @user.last_name } ], todo["assignees"]
  end

  test "a completed Todo reports its completion" do
    @mine.recordable.complete!(by: @user)
    get "/api/v1/recordings", params: { assigned_to: @user.id }, headers: @auth
    todo = JSON.parse(response.body)["recordings"].first["todo"]
    assert todo["completed"]
    assert todo["completed_at"].present?
  end

  test "non-Todo recordings carry no todo payload" do
    get "/api/v1/recordings", params: { type: "Todoset" }, headers: @auth
    assert_response :success
    assert_not JSON.parse(response.body)["recordings"].first.key?("todo")
  end

  test "the assigned_to parameter and the todo payload are documented in the OpenAPI spec" do
    spec = OpenapiGenerator.call
    params = spec.dig("paths", "/recordings", "get", "parameters").map { |p| p["name"] }
    assert_includes params, "assigned_to"
    assert spec.dig("components", "schemas", "Recording", "properties", "todo")
  end

  private

  def compose_todo(title, due_on: nil, assignees: [])
    recording = Recording.compose!(bucket: @project, creator: @user, parent: @todolist,
                                   recordable: Todo.new(due_on: due_on), title: title)
    assignees.each { |user| TodoAssignment.create!(todo: recording.recordable, user: user) }
    recording
  end
end
