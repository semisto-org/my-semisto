require "test_helper"

# v2 : l'onglet « Tâches » d'une session (`GET /api/v1/my/academy/sessions/:id/tasks`),
# jumeau de l'écran v1 `participant_lists/tasks`, et ses deux gestes : ajouter une
# tâche dans les tâches libres (`POST .../tasks`) et activer l'outil sur une
# session qui n'en a pas (`POST .../tasks/seed`). Garde : appartenance au projet,
# sans grant ; écrire demande d'écrire dans le projet.
class ApiAcademySessionTasksTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @user = users(:two) # simple membre du hub, sans grant
    sign_in_as @user
    post switch_hub_path(@hub)

    @activity = Project.create!(hub: @hub, name: "Concevoir sa forêt comestible", kind: "academy", academy_status: "confirmed",
                                registration_mode: "closed", creator: @user, access: "invite_only")
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
  end

  def lire
    get "/api/v1/my/academy/sessions/#{@list.id}/tasks"
    assert_response :success
    JSON.parse(response.body)["academy_session_tasks"]
  end

  test "a session without the tool offers to enable it; enabling installs it once" do
    t = lire
    assert_nil t["todoset"]
    assert t["can_enable"]
    assert_nil t["outil_url"]
    assert_equal "/app/academy/sessions/#{@list.id}/taches", t.dig("entete", "onglets").find { |o| o["cle"] == "tasks" }["url"]

    post "/api/v1/my/academy/sessions/#{@list.id}/tasks/seed", headers: ORIGIN
    assert_response :created
    post "/api/v1/my/academy/sessions/#{@list.id}/tasks/seed", headers: ORIGIN
    assert_response :created
    assert_equal 1, @activity.tools.where(kind: "todoset").count

    t = lire
    assert t["todoset"]
    assert_not t["can_enable"]
    assert_equal "/app/projets/#{@activity.id}/taches", t["outil_url"]
  end

  test "adding a task does not install the tool: 422 tool_missing" do
    assert_no_difference -> { Todo.count } do
      post "/api/v1/my/academy/sessions/#{@list.id}/tasks", headers: ORIGIN, as: :json, params: { title: "Trop tôt" }
    end
    assert_response :unprocessable_content
    assert_equal "tool_missing", JSON.parse(response.body).dig("error", "code")
    assert_not @activity.tools.exists?(kind: "todoset")
  end

  test "adding a task: loose list, due date, only a member of the session can be assigned, a blank title is refused" do
    autre = users(:one)
    post "/api/v1/my/academy/sessions/#{@list.id}/tasks/seed", headers: ORIGIN
    post "/api/v1/my/academy/sessions/#{@list.id}/tasks", headers: ORIGIN, as: :json,
         params: { title: "  Imprimer   les feuilles ", due_on: "2027-01-05", assignee_ids: [ @user.id, autre.id ] }
    assert_response :created
    todo = Recording.find(JSON.parse(response.body).dig("tache", "id"))
    assert_equal "Imprimer les feuilles", todo.title
    assert_equal Date.new(2027, 1, 5), todo.recordable.due_on
    assert_equal [ @user.id ], todo.recordable.assignee_ids, "not a member of the session: not assignable"
    assert todo.parent.recordable.loose
    assert_nil JSON.parse(response.body)["avertissement"], "nobody away: no warning"

    # #823, comme v1 : une personne absente est assignée quand même, et la réponse le dit.
    @user.update!(away_from: Date.current, away_until: Date.current + 3)
    post "/api/v1/my/academy/sessions/#{@list.id}/tasks", headers: ORIGIN, as: :json, params: { title: "Pendant l'absence", assignee_ids: [ @user.id ] }
    assert_response :created
    corps = JSON.parse(response.body)
    assert_equal [ @user.id ], corps["absent_assignees"].map { |a| a["id"] }
    assert_match "de retour le", corps["avertissement"]
    @user.update!(away_from: nil, away_until: nil)

    t = lire
    assert_equal [ "Imprimer les feuilles", "Pendant l'absence" ], t.dig("todoset", "libres", "taches").map { |x| x["title"] }
    assert_equal [ @user.id ], t["personnes"].map { |p| p["id"] }

    post "/api/v1/my/academy/sessions/#{@list.id}/tasks", headers: ORIGIN, as: :json, params: { title: "  " }
    assert_response :unprocessable_content
    assert_equal "title_required", JSON.parse(response.body).dig("error", "code")

    [ "demain", "2027-13-40", "05/01/2027" ].each do |brut|
      assert_no_difference -> { Todo.count } do
        post "/api/v1/my/academy/sessions/#{@list.id}/tasks", headers: ORIGIN, as: :json, params: { title: "Daté", due_on: brut }
      end
      assert_response :unprocessable_content
      assert_equal [ "invalid_due_on", "due_on" ], JSON.parse(response.body)["error"].values_at("code", "field"), brut
    end
    post "/api/v1/my/academy/sessions/#{@list.id}/tasks", headers: ORIGIN, as: :json, params: { title: "Sans date", due_on: "" }
    assert_response :created
    assert_nil Recording.find(JSON.parse(response.body).dig("tache", "id")).recordable.due_on
  end

  test "who only reads the session can neither add nor enable" do
    activity = @activity
    stub_singleton(Project, :accessible_to, ->(*_a, **_k) { Project.none }) do
      stub_singleton(Project, :readable_in_hub, ->(*_a, **_k) { Project.where(id: activity.id) }) do
        t = lire
        assert_not t["can_write"]
        assert_not t["can_enable"]
        assert_empty t["personnes"]
        post "/api/v1/my/academy/sessions/#{@list.id}/tasks/seed", headers: ORIGIN
        assert_response :forbidden
        assert_equal "read_only_project", JSON.parse(response.body).dig("error", "code")
        post "/api/v1/my/academy/sessions/#{@list.id}/tasks", headers: ORIGIN, params: { title: "Non" }
        assert_response :forbidden
      end
    end
    assert_not @activity.tools.exists?(kind: "todoset")
  end

  test "a hub that does not offer the tool: nothing to enable" do
    @hub.update!(disabled_tools: [ "todoset" ])
    t = lire
    assert_not t["can_enable"]
    assert_not t["can_write"]
    post "/api/v1/my/academy/sessions/#{@list.id}/tasks/seed", headers: ORIGIN
    assert_response :unprocessable_content
    assert_equal "tool_unavailable", JSON.parse(response.body).dig("error", "code")
  end

  test "outside the project, or another hub: 404" do
    outsider = User.create!(email_address: "outsider@exemple.org", password: "secret-password-123", first_name: "Hors", last_name: "Projet")
    @hub.memberships.create!(user: outsider, role: "member")
    sign_in_as outsider
    post switch_hub_path(@hub)
    get "/api/v1/my/academy/sessions/#{@list.id}/tasks"
    assert_response :not_found
    post "/api/v1/my/academy/sessions/#{@list.id}/tasks/seed", headers: ORIGIN
    assert_response :not_found
    assert_not @activity.tools.exists?(kind: "todoset")

    sign_in_as users(:one)
    post switch_hub_path(@hub)
    far = Current.set(user: users(:one), hub: hubs(:catalunya)) do
      p = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "academy", creator: users(:one))
      p.install_tool!(kind: "participant_list", name: "Participants", creator: users(:one)).root_recording
    end
    get "/api/v1/my/academy/sessions/#{far.id}/tasks"
    assert_response :not_found
  end
end
