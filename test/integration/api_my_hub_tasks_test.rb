# frozen_string_literal: true

require "test_helper"

# La section « Tâches » du collectif : un todoset hors projet, ouvert à tous les
# membres actifs, où l'on migre des listes et des tâches venues des projets.
class ApiMyHubTasksTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @other_one = users(:two)
    @headers = auth(@user)
  end

  def todoset_json(headers = @headers)
    get "/api/v1/my/hub_tasks/todoset", headers: headers
    assert_response :success
    JSON.parse(response.body)["project_todoset"]
  end

  def create_list(title = "Rangement de la grange")
    todoset_id = todoset_json.dig("todoset", "id")
    post "/api/v1/todosets/#{todoset_id}/todolists", params: { title: title }, headers: @headers, as: :json
    assert_response :created
    JSON.parse(response.body).dig("recording", "id")
  end

  def create_task(list_id, title = "Trier les outils")
    post "/api/v1/todolists/#{list_id}/todos", params: { title: title }, headers: @headers, as: :json
    assert_response :created
    JSON.parse(response.body).dig("recording", "id")
  end

  def project_with_list
    project = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @user, access: "invite_only")
    project.project_memberships.create!(user: @user)
    todoset = project.install_tool!(kind: "todoset", name: "Tâches", creator: @user).root_recording
    list = Todolist.add_to!(todoset, creator: @user, title: "Semis de printemps")
    task = TodoComposer.add!(list, creator: @user, attrs: { title: "Commander les graines", assignee_ids: [ @user.id ] })
    [ project, list, task ]
  end

  test "an active member opens the section, created once, outside any project" do
    body = todoset_json
    assert body.dig("projet", "collectif")
    assert_equal "Tâches", body.dig("projet", "name")
    assert_not body.dig("projet", "read_only")
    library = Library.find_by!(hub: @hub)
    assert_equal library.todoset_recording_id, body.dig("todoset", "id")
    assert_equal "Library", library.todoset_recording.bucket_type

    assert_no_difference "Recording.where(recordable_type: 'Todoset').count" do
      todoset_json(auth(@other_one))
    end
  end

  test "a member who left is refused" do
    @user.member.member_enrollments.find_by!(hub: @hub).update!(left_on: Date.current - 1, leave_reason: "demission")
    get "/api/v1/my/hub_tasks/todoset", headers: @headers
    assert_response :forbidden
  end

  test "lists and to-dos are written through the usual doors, and every active member sees them" do
    list_id = create_list
    task_id = create_task(list_id)

    body = todoset_json(auth(@other_one))
    list = body.dig("todoset", "listes").find { _1["id"] == list_id }
    assert_equal [ "Trier les outils" ], list["taches"].map { _1["title"] }
    assert_includes body.dig("todoset", "personnes").map { _1["id"] }, @other_one.id

    patch "/api/v1/recordings/#{task_id}", params: { completed: true }, headers: auth(@other_one), as: :json
    assert_response :success
    assert Recording.find(task_id).recordable.completed?
  end

  test "a list of the section answers its gestures (bookmark), without spotlight" do
    list_id = create_list
    get "/api/v1/recordings/#{list_id}/gestures", headers: @headers
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal false, body["spotlightable"]
    assert_equal false, body["movable"]
    assert_equal false, body["bookmarked"]
  end

  test "drag and drop: a to-do changes place within its list and moves to another list" do
    a_list = create_list
    b_list = create_list
    t1 = create_task(a_list, "Un")
    t2 = create_task(a_list, "Deux")

    patch "/api/v1/todolists/#{a_list}/todos/reorder", params: { order: [ { id: t2, position: 0 }, { id: t1, position: 1 } ] }, headers: @headers, as: :json
    assert_response :no_content
    assert_operator Recording.find(t2).position, :<, Recording.find(t1).position

    patch "/api/v1/todolists/#{b_list}/todos/reorder", params: { order: [ { id: t1, position: 0 } ] }, headers: @headers, as: :json
    assert_response :no_content
    assert_equal b_list, Recording.find(t1).parent_id
  end

  test "a to-do is assigned to any active member, never to someone who left" do
    task_id = create_task(create_list)

    patch "/api/v1/todos/#{task_id}", params: { assignee_ids: [ @other_one.id ] }, headers: @headers, as: :json
    assert_response :success
    assert_equal [ @other_one.id ], Recording.find(task_id).recordable.assignee_ids

    other_task = create_task(Recording.find(task_id).parent_id, "Balayer")
    @other_one.member.member_enrollments.find_by!(hub: @hub).update!(left_on: Date.current - 1, leave_reason: "demission")
    patch "/api/v1/todos/#{other_task}", params: { assignee_ids: [ @other_one.id ] }, headers: @headers, as: :json
    assert_response :unprocessable_content
    assert_equal "not_project_members", JSON.parse(response.body).dig("error", "code")
  end

  test "the list page and the to-do page answer for the section" do
    list_id = create_list
    task_id = create_task(list_id)

    get "/api/v1/my/hub_tasks/todolists/#{list_id}", headers: @headers
    assert_response :success
    body = JSON.parse(response.body)["project_todolist"]
    assert body.dig("projet", "collectif")
    assert_equal "Rangement de la grange", body.dig("liste", "title")

    get "/api/v1/my/hub_tasks/todos/#{task_id}", headers: @headers
    assert_response :success
    body = JSON.parse(response.body)["project_todo"]
    assert body.dig("project", "collectif")
    assert body.dig("project", "writable")
    assert_includes body["people"].map { _1["id"] }, @other_one.id
  end

  test "groups: a list of the section becomes a group of another one and back; the list page offers people and other lists" do
    barn = create_list
    orchard = create_list("Verger")
    task = create_task(orchard, "Tailler")

    get "/api/v1/my/hub_tasks/todolists/#{barn}", headers: @headers
    assert_response :success
    todoset = JSON.parse(response.body).dig("project_todolist", "todoset")
    assert_equal [ orchard ], todoset["autres_listes"].map { _1["id"] }
    assert_includes todoset["personnes"].map { _1["id"] }, @other_one.id

    post "/api/v1/todolists/#{orchard}/demote", params: { target_todolist_id: barn }, headers: @headers, as: :json
    assert_response :success
    group = Recording.find(orchard)
    assert_equal [ "TodoGroup", barn, "Library" ], [ group.recordable_type, group.parent_id, group.bucket_type ]
    assert_equal orchard, Recording.find(task).parent_id

    post "/api/v1/todo_groups/#{orchard}/promote", headers: @headers, as: :json
    assert_response :success
    assert_equal "Todolist", group.reload.recordable_type
    assert_equal Library.find_by!(hub: @hub).todoset_recording_id, group.parent_id
  end

  test "a project list is not reachable through the section's pages" do
    _project, list, task = project_with_list
    get "/api/v1/my/hub_tasks/todolists/#{list.id}", headers: @headers
    assert_response :not_found
    get "/api/v1/my/hub_tasks/todos/#{task.id}", headers: @headers
    assert_response :not_found
  end

  test "import moves a whole project list into the section, nothing left in the project" do
    project, list, task = project_with_list

    post "/api/v1/my/hub_tasks/import", params: { recording_id: list.id }, headers: @headers, as: :json
    assert_response :success

    library = Library.find_by!(hub: @hub)
    list.reload
    assert_equal library, list.bucket
    assert_equal library.todoset_recording_id, list.parent_id
    assert_equal library, task.reload.bucket
    assert_equal [ @user.id ], task.recordable.assignee_ids
    assert_not Recording.where(bucket: project, recordable_type: "Todo").exists?

    # Tout membre actif la voit, sans être membre du projet d'origine.
    body = todoset_json(auth(@other_one))
    assert_includes body.dig("todoset", "listes").map { _1["id"] }, list.id
  end

  test "import moves a single project to-do into a list of the section, or with the loose ones" do
    _project, _list, task = project_with_list
    destination = create_list("Accueil")

    post "/api/v1/my/hub_tasks/import", params: { recording_id: task.id, destination_id: destination }, headers: @headers, as: :json
    assert_response :success
    assert_equal destination, task.reload.parent_id
    assert_equal "Library", task.bucket_type

    _p2, _l2, other_task = project_with_list
    post "/api/v1/my/hub_tasks/import", params: { recording_id: other_task.id }, headers: @headers, as: :json
    assert_response :success
    assert other_task.reload.parent.recordable.loose
  end

  test "import is refused from a project one only reads, and to a destination outside the section" do
    project, list, task = project_with_list
    post "/api/v1/my/hub_tasks/import", params: { recording_id: list.id }, headers: auth(@other_one), as: :json
    assert_includes [ 403, 404 ], response.status
    assert_equal project, list.reload.bucket

    _p, other_list, _t = project_with_list
    post "/api/v1/my/hub_tasks/import", params: { recording_id: task.id, destination_id: other_list.id }, headers: @headers, as: :json
    assert_response :not_found
    assert_equal project, task.reload.bucket
  end

  test "a project to-do can also be moved into the section by « Déplacer… »" do
    project, _list, task = project_with_list
    destination = create_list("Accueil")

    get "/api/v1/my/projects/#{project.id}/todos/#{task.id}/destinations", headers: @headers
    assert_response :success
    group = JSON.parse(response.body).dig("destinations", "move").first
    assert group.dig("project", "collectif")
    assert_equal "Tâches", group.dig("project", "name")
    assert_includes group["entries"].map { _1["id"] }, destination

    patch "/api/v1/recordings/#{task.id}/move", params: { destination_parent_id: destination }, headers: @headers, as: :json
    assert_response :success
    assert_equal "Library", task.reload.bucket_type
  end

  test "a to-do of the section opens on its React page, and « Mes tâches » names the section" do
    list_id = create_list
    task_id = create_task(list_id)
    task = Recording.find(task_id)

    assert_equal "/tasks/todos/#{task_id}", LinkV2.app_path(task)
    assert_equal "/tasks/todolists/#{list_id}", LinkV2.app_path(task.parent)
    assert_equal "/tasks", LinkV2.app_path(task.ancestor_todoset)

    row = MyTasks.ligne(task, detail: true)
    assert_equal "Tâches", row[:project]
    assert_nil row[:project_id]
    assert row[:collectif]
    assert_equal "/tasks/todos/#{task_id}", row[:lien]
  end

  test "the library folders keep their own access rule" do
    library = Library.ensure_for!(@hub, creator: @user)
    task = Recording.find(create_task(create_list))
    assert LibraryAccess.can_see?(@other_one, task)
    assert LibraryAccess.in_folders?(library.root_recording)
    assert_not LibraryAccess.in_folders?(task)
  end

  private

  def auth(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s, "Accept" => "application/json" }
  end
end
