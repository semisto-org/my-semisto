require "test_helper"

# #345 — PATCH /api/v1/recordings/{id} : le cycle de vie complet des recordings passe
# par l'API (titre, corps, échéance) et une tâche se coche depuis un agent externe.
class ApiRecordingsUpdateTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    @project = Project.create!(hub: @hub, name: "P", kind: "circle", creator: @user)
    todoset = Recording.compose!(bucket: @project, creator: @user, recordable: Todoset.new, title: "Tâches")
    @todolist = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                                   recordable: Todolist.new, title: "Liste")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: @todolist,
                               recordable: Todo.new, title: "Test de to-do")

    @board = Recording.compose!(bucket: @project, creator: @user, recordable: MessageBoard.new, title: "Board")
    @message = Recording.compose!(bucket: @project, creator: @user, parent: @board,
                                  recordable: Message.new, title: "Annonce")
  end

  # ── Auth & scope ───────────────────────────────────────────────────────────

  test "requires a valid token" do
    patch "/api/v1/recordings/#{@todo.id}", params: { title: "X" }
    assert_response :unauthorized
  end

  test "refuses a token without the projecto scope" do
    planto = ApiToken.create!(user: @user, hub: @hub, name: "planto", scopes: %w[planto])
    patch "/api/v1/recordings/#{@todo.id}", params: { title: "X" },
          headers: { "Authorization" => "Bearer #{planto.raw_token}" }
    assert_response :forbidden
  end

  # ── Champs ─────────────────────────────────────────────────────────────────

  test "updates the title and records an activity event" do
    assert_difference -> { Event.where(target: @todo, action: "updated").count }, 1 do
      patch "/api/v1/recordings/#{@todo.id}", params: { title: "Titre revu" }, headers: @auth
    end
    assert_response :success
    assert_equal "Titre revu", @todo.reload.title
    assert_equal "Titre revu", JSON.parse(response.body)["recording"]["title"]
  end

  test "updates the body of a recordable that has one" do
    patch "/api/v1/recordings/#{@message.id}", params: { body: "<div>Nouveau corps</div>" }, headers: @auth
    assert_response :success
    assert_includes @message.reload.recordable.body.to_s, "Nouveau corps"
  end

  test "updates the due date of a todo, and clears it" do
    patch "/api/v1/recordings/#{@todo.id}", params: { due_on: "2026-08-01" }, headers: @auth
    assert_response :success
    assert_equal Date.new(2026, 8, 1), @todo.reload.recordable.due_on

    patch "/api/v1/recordings/#{@todo.id}", params: { due_on: "" }, headers: @auth
    assert_response :success
    assert_nil @todo.reload.recordable.due_on
  end

  # ── Complétion (le cas bloquant de l'issue) ────────────────────────────────

  test "completes a todo through the model's completion mechanics" do
    assert_difference -> { Event.where(target: @todo, action: "completed").count }, 1 do
      patch "/api/v1/recordings/#{@todo.id}", params: { completed: true }, headers: @auth
    end
    assert_response :success

    todo = @todo.reload.recordable
    assert todo.completed?
    assert todo.completed_at.present?
    assert_equal @user, todo.completer # la mécanique du modèle pose l'auteur
  end

  test "reopens a completed todo and records the event" do
    @todo.recordable.complete!(by: @user)

    assert_difference -> { Event.where(target: @todo, action: "reopened").count }, 1 do
      patch "/api/v1/recordings/#{@todo.id}", params: { completed: false }, headers: @auth
    end
    assert_response :success

    todo = @todo.reload.recordable
    assert_not todo.completed?
    assert_nil todo.completed_at
  end

  test "completing an already completed todo is idempotent" do
    @todo.recordable.complete!(by: @user)
    patch "/api/v1/recordings/#{@todo.id}", params: { completed: true }, headers: @auth
    assert_response :success
    assert @todo.reload.recordable.completed?
  end

  test "title and completion can be sent together" do
    patch "/api/v1/recordings/#{@todo.id}",
          params: { title: "Fini", completed: true }, headers: @auth
    assert_response :success
    assert_equal "Fini", @todo.reload.title
    assert @todo.recordable.completed?
  end

  # `completed` sur autre chose qu'une tâche n'a pas de sens : on refuse AVANT de
  # muter quoi que ce soit.
  test "completed on a non-Todo recordable returns 422 and mutates nothing" do
    patch "/api/v1/recordings/#{@message.id}",
          params: { title: "Ne doit pas passer", completed: true }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "completed_todo_only", JSON.parse(response.body).dig("error", "code")
    assert_equal "Annonce", @message.reload.title
  end

  # ── Isolation hub ──────────────────────────────────────────────────────────

  test "cannot update a recording of another hub" do
    other = Project.create!(hub: hubs(:catalunya), name: "O", kind: "circle", creator: @user)
    foreign = Recording.compose!(bucket: other, creator: @user, recordable: MessageBoard.new, title: "X")

    patch "/api/v1/recordings/#{foreign.id}", params: { title: "Piraté" }, headers: @auth
    assert_response :not_found
    assert_equal "X", foreign.reload.title
  end

  # ── OpenAPI ────────────────────────────────────────────────────────────────

  test "the PATCH path is published in the OpenAPI spec" do
    spec = OpenapiGenerator.call
    patch_spec = spec.dig("paths", "/recordings/{id}", "patch")
    assert patch_spec
    assert_includes patch_spec["parameters"].map { |p| p["name"] }, "completed"
  end
end
