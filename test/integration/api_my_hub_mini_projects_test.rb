# frozen_string_literal: true

require "test_helper"

# A list of the hub's « Tâches » section as a mini-project, and lists kept to
# some groups (`TodolistGroupGrant`): nobody else meets them, anywhere.
class ApiMyHubMiniProjectsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @outsider = users(:two)
  end

  def auth(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s, "Accept" => "application/json" }
  end

  def board = @board ||= Group.create!(hub: @hub, name: "CA").tap { |g| GroupMembership.create!(group: g, user: @user) }

  def call(verb, path, user: @user, **params)
    public_send(verb, "/api/v1#{path}", params: (verb == :get ? params : params.to_json), headers: auth(user).merge(verb == :get ? {} : { "CONTENT_TYPE" => "application/json" }))
    response.body.present? ? JSON.parse(response.body) : {}
  end

  def create(user: @user, status: :created, **attrs)
    body = call(:post, "/my/hub_tasks/todolists", user: user, title: "Semisto Day", **attrs)
    assert_response status, response.body
    body["project_todolist"] || body
  end

  def task(list_id, title = "Réserver la salle", **attrs)
    body = call(:post, "/todolists/#{list_id}/todos", title: title, **attrs)
    assert_response :created, response.body
    body.dig("recording", "id")
  end

  def lists_of(user) = call(:get, "/my/hub_tasks/todoset", user: user).dig("project_todoset", "todoset", "lists")

  test "a mini-project is born with its objective, its responsible person and its end, and shows its steps" do
    page = create(mini_project: true, objective: "  Réunir   les membres ", responsible_id: @outsider.id, ends_on: "2027-06-30")
    id = page.dig("list", "id")
    assert_equal [ true, "Réunir les membres", "2027-06-30", @outsider.id, [] ],
                 page["list"].values_at("mini_project", "objective", "ends_on") + [ page.dig("list", "responsible", "id"), page.dig("list", "access_groups") ]
    assert Recording.find(id).subscribed?(@outsider)
    assert_equal 1, Notification.where(recipient: @outsider, recording_id: id, kind: "assignment").count

    step = call(:post, "/todolists/#{id}/todo_groups", title: "Lieu").dig("recording", "id")
    done = task(step)
    call(:patch, "/recordings/#{done}", completed: true)
    list = lists_of(@outsider).find { _1["id"] == id }
    assert list["mini_project"]
    assert_equal step, list["completed"].first["group_id"]
  end

  test "each key moves alone, and turning back into a plain list keeps the tasks" do
    id = create(mini_project: true, objective: "Réunir").dig("list", "id")
    task(id)
    page = call(:patch, "/my/hub_tasks/todolists/#{id}", ends_on: "2027-03-01")["project_todolist"]
    assert_equal [ "Réunir", "2027-03-01" ], page["list"].values_at("objective", "ends_on")
    page = call(:patch, "/my/hub_tasks/todolists/#{id}", mini_project: false, ends_on: nil)["project_todolist"]
    assert_equal [ false, nil, 1 ], [ page.dig("list", "mini_project"), page.dig("list", "ends_on"), page.dig("list", "tasks").size ]
  end

  test "named refusals" do
    assert_equal "title_required", call(:post, "/my/hub_tasks/todolists", title: " ").dig("error", "code")
    assert_equal "invalid_date", create(status: :unprocessable_content, ends_on: "demain").dig("error", "code")
    assert_equal "unknown_person", create(status: :unprocessable_content, responsible_id: 0).dig("error", "code")
    foreign = Group.create!(hub: hubs(:catalunya), name: "Autre")
    assert_equal "unknown_group", create(status: :unprocessable_content, group_ids: [ foreign.id ]).dig("error", "code")
    assert_equal 0, Recording.where(recordable_type: "Todolist", title: "Semisto Day").count
  end

  test "a restricted list exists for its group only: section, pages, search, destinations, comments" do
    id = create(group_ids: [ board.id ]).dig("list", "id")
    step = call(:post, "/todolists/#{id}/todo_groups", title: "Budget").dig("recording", "id")
    todo = task(step, "Négocier le bail secret")
    sub = call(:post, "/recordings/#{todo}/subtasks", title: "Appeler le notaire").dig("recording", "id")
    Recording.find(sub).comment!(creator: @user, body: "<p>Montant confidentiel</p>")

    assert_includes lists_of(@user).map { _1["id"] }, id
    assert_not_includes lists_of(@outsider).map { _1["id"] }, id
    [ "/my/hub_tasks/todolists/#{id}", "/my/hub_tasks/todos/#{todo}", "/recordings/#{todo}", "/recordings/#{id}" ].each do |path|
      call(:get, path)
      assert_response :success, path
      call(:get, path, user: @outsider)
      assert_response :not_found, path
    end
    call(:post, "/todolists/#{step}/todos", user: @outsider, title: "Intrusion")
    assert_response :not_found
    call(:patch, "/my/hub_tasks/todolists/#{id}", user: @outsider, group_ids: [])
    assert_response :not_found

    under = LibraryAccess.subtree_ids(id)
    assert_operator under.size, :>=, 4
    assert_empty Recording.visible_to(@outsider, @hub).where(id: under)
    assert_empty Recording.openable_by(@outsider, @hub).where(id: under)
    assert_equal under.sort, Recording.visible_to(@user, @hub).where(id: under).pluck(:id).sort

    assert_includes MeetingAction.hub_task_lists(@user, @hub).map { _1.first.id }, id
    assert_not_includes MeetingAction.hub_task_lists(@outsider, @hub).map { _1.first.id }, id
    offered = TodoDestinations.new(@outsider, @hub).lists.flat_map { |g| g[:entries].map(&:last) }
    assert_empty offered & [ id, step ]
  end

  test "its tasks go only to people who see it, and following the whole section does not reveal it" do
    todoset = call(:get, "/my/hub_tasks/todoset").dig("project_todoset", "todoset", "id")
    Recording.find(todoset).subscribe!(@outsider)
    page = create(group_ids: [ board.id ])
    id = page.dig("list", "id")
    assert_equal [ @user.id ], page.dig("todoset", "people").map { _1["id"] }

    assert_no_difference -> { Notification.where(recipient: @outsider).count } do
      task(id)
    end
    call(:post, "/todolists/#{id}/todos", title: "Refusée", assignee_ids: [ @outsider.id ])
    assert_response :unprocessable_content

    other = create.dig("list", "id")
    moved = task(other, "Trier", assignee_ids: [ @outsider.id ])
    call(:patch, "/todolists/#{id}/todos/reorder", order: [ { id: moved, position: 0 } ])
    assert_response :no_content
    assert_equal [ id, [] ], [ Recording.find(moved).parent_id, Recording.find(moved).recordable.assignee_ids ]
  end

  test "closing an open list withdraws it from those who lose it; its responsible person keeps it" do
    id = create.dig("list", "id")
    todo = task(id, assignee_ids: [ @outsider.id ])
    Recording.find(id).subscribe!(@outsider)
    assert Notification.exists?(recipient: @outsider, recording_id: todo)

    call(:patch, "/my/hub_tasks/todolists/#{id}", group_ids: [ board.id ])
    assert_response :success
    assert_empty Recording.find(todo).recordable.assignee_ids
    assert_not Recording.find(id).subscribed?(@outsider)
    assert_not Notification.exists?(recipient: @outsider, recording_id: todo)

    call(:patch, "/my/hub_tasks/todolists/#{id}", responsible_id: @outsider.id)
    assert_includes lists_of(@outsider).map { _1["id"] }, id
    call(:patch, "/my/hub_tasks/todolists/#{id}", responsible_id: nil)
    assert_not_includes lists_of(@outsider).map { _1["id"] }, id
  end

  test "nobody closes a list on themselves" do
    id = create.dig("list", "id")
    body = call(:patch, "/my/hub_tasks/todolists/#{id}", user: @outsider, group_ids: [ board.id ])
    assert_response :unprocessable_content
    assert_equal "would_lock_you_out", body.dig("error", "code")
    assert_not TodolistGroupGrant.exists?(recording_id: id)
  end

  test "regrouping keeps what was kept: a step leaving a restricted list stays restricted; a mini-project is not regrouped" do
    id = create(group_ids: [ board.id ]).dig("list", "id")
    step = call(:post, "/todolists/#{id}/todo_groups", title: "Budget").dig("recording", "id")
    call(:post, "/todo_groups/#{step}/promote")
    assert_response :success
    assert_not_includes lists_of(@outsider).map { _1["id"] }, step

    mini = create(mini_project: true).dig("list", "id")
    call(:post, "/todolists/#{mini}/demote", target_todolist_id: id)
    assert_response :unprocessable_content

    open = create.dig("list", "id")
    call(:post, "/todolists/#{step}/demote", target_todolist_id: open)
    assert_response :success
    assert_not TodolistGroupGrant.exists?(recording_id: step)
  end

  test "files join a list and leave it, for those who see it" do
    id = create(group_ids: [ board.id ]).dig("list", "id")
    bytes = "Programme de la journée"
    blob = ApiDirectUpload.reserve!(user: @user, hub: @hub, filename: "programme.txt", byte_size: bytes.bytesize,
                                    checksum: Digest::MD5.base64digest(bytes), content_type: "text/plain")
    blob.service.upload(blob.key, StringIO.new(bytes))
    call(:post, "/my/hub_tasks/todolists/#{id}/files", user: @outsider, signed_ids: [ blob.signed_id ])
    assert_response :not_found
    page = call(:post, "/my/hub_tasks/todolists/#{id}/files", signed_ids: [ blob.signed_id ])["project_todolist"]
    assert_response :created
    assert_equal [ "programme.txt" ], page["files"].map { _1["name"] }
    page = call(:delete, "/my/hub_tasks/todolists/#{id}/files/#{page["files"].first["id"]}")["project_todolist"]
    assert_equal [], page["files"]
    assert_equal "files_required", call(:post, "/my/hub_tasks/todolists/#{id}/files").dig("error", "code")
  end
end
