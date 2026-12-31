require "test_helper"

# v2 « Mes tâches » : les gestes de la v1, par l'API (création rapide, déplacer).
# Ce que ce banc gèle :
# - `choices` donne, hub par hub, les projets où une to-do peut naître, les
#   réunions à venir (organisateur ou non) et les destinations de « Déplacer » ;
# - la création rapide va vers un projet, une réunion ou un rappel, avec les
#   règles de `QuickTask` (un titre, une cible), et dit ce qui est né ;
# - déplacer passe par `TaskMove` : une destination hors de la table offerte
#   (autre hub, projet inconnu) est refusée et rien ne bouge ;
# - écrire exige la même origine et le hub de la ligne.
class ApiMyTasksActionsTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @me, access: "invite_only")
    @projet.project_memberships.create!(user: @me)
    @projet.project_memberships.create!(user: @other_one)
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @me).root_recording
    @selected_list = Recording.compose!(bucket: @projet, creator: @me, parent: @todoset, recordable: Todolist.new, title: "Chantier")
    @other_list = Recording.compose!(bucket: @projet, creator: @me, parent: @todoset, recordable: Todolist.new, title: "Récolte")
    sign_in_as @me
  end

  teardown { Current.user = nil }

  def request_headers(hub = @hub)
    { "Content-Type" => "application/json", "Origin" => "http://www.example.com", "X-Hub-Id" => hub.id.to_s }
  end

  def corps = JSON.parse(response.body)

  def reunion!(title, organisateur:, participants: [])
    schedule = @projet.tools.find_by(kind: "schedule")&.root_recording ||
               @projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @other_one).root_recording
    at_time = 3.days.from_now.change(hour: 10)
    entry = Recording.compose!(bucket: @projet, creator: @other_one, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: at_time, ends_at: at_time + 2.hours, meeting_type: @hub.meeting_types.create!(name: "Cercle #{title}")),
      title: title).recordable
    entry.designate_organizers!([ organisateur.id ])
    entry.designate_participants!(participants.map(&:id)) if participants.any?
    entry
  end

  def tache(title, liste: @selected_list)
    r = Recording.compose!(bucket: @projet, creator: @me, parent: liste, recordable: Todo.new, title: title)
    TodoAssignment.create!(todo: r.recordable, user: @me, assigner: @me)
    r
  end

  test "choices : projets, réunions et destinations, hub par hub" do
    reunion!("Cercle verger", organisateur: @me)
    get "/api/v1/my/tasks/choices"
    assert_response :success
    hub = corps.dig("my_task_choices", "hubs").find { _1["id"] == @hub.id }
    assert_includes hub["projects"].map { _1["name"] }, "Verger"
    assert_equal [ [ "Cercle verger", true ] ], hub["meetings"].map { [ _1["title"], _1["organizes"] ] }
    orchard = hub["destinations"].find { _1["project"] == "Verger" }
    assert_equal "project:#{@projet.id}", orchard["entries"].first["value"], "« Tâches libres » d'abord"
    assert_includes orchard["entries"].map { _1["value"] }, "list:#{@selected_list.id}"
  end

  test "créer une tâche dans un projet : dans les Tâches libres, assignée à moi" do
    post "/api/v1/my/tasks", params: { title: "Tailler les pommiers", destination: "project", project_id: @projet.id, due_on: Date.current.iso8601 }.to_json, headers: request_headers
    assert_response :created
    back = corps["my_task"]
    todo = Recording.find(back["id"])
    assert_equal "Tailler les pommiers", todo.title
    assert todo.parent.recordable.loose?
    assert_equal [ @me ], todo.recordable.assignees.to_a
    assert_equal "/app/projects/#{@projet.id}/todos/#{todo.id}", back["url"]
    assert_equal I18n.t("my_tasks.quick.done_project", project: "Verger"), back["message"]
  end

  test "créer un point de réunion : à l'ordre du jour si j'organise, proposé sinon" do
    organized = reunion!("Cercle A", organisateur: @me)
    post "/api/v1/my/tasks", params: { title: "Budget", destination: "meeting", schedule_entry_id: organized.id }.to_json, headers: request_headers
    assert_response :created
    assert_equal [ "Budget" ], organized.agenda_items.pluck(:title)
    assert_match "ordre du jour", corps.dig("my_task", "message")

    proposed = reunion!("Cercle B", organisateur: @other_one, participants: [ @me ])
    post "/api/v1/my/tasks", params: { title: "Haies", destination: "meeting", schedule_entry_id: proposed.id }.to_json, headers: request_headers
    assert_response :created
    assert_equal [ "Haies" ], proposed.agenda_proposals.pluck(:title)
    assert_match "proposé", corps.dig("my_task", "message")
  end

  test "créer un rappel à soi, dans le hub de la requête" do
    post "/api/v1/my/tasks", params: { title: "Appeler la pépinière", destination: "reminder" }.to_json, headers: request_headers
    assert_response :created
    reminder = PersonalReminder.find(corps.dig("my_task", "id"))
    assert_equal [ @me, @hub ], [ reminder.user, reminder.hub ]
  end

  test "créer sans titre ou sans projet : 422 invalid avec la phrase du modèle" do
    post "/api/v1/my/tasks", params: { title: " ", destination: "project", project_id: @projet.id }.to_json, headers: request_headers
    assert_response :unprocessable_content
    assert_equal "invalid", corps.dig("error", "code")
    assert_includes corps.dig("error", "messages"), I18n.t("my_tasks.quick.title_missing")

    post "/api/v1/my/tasks", params: { title: "X", destination: "project", project_id: 0 }.to_json, headers: request_headers
    assert_includes corps.dig("error", "messages"), I18n.t("my_tasks.quick.project_missing")
  end

  test "créer sans la même origine : refusé, rien ne naît" do
    assert_no_difference -> { PersonalReminder.count } do
      post "/api/v1/my/tasks", params: { title: "X", destination: "reminder" }.to_json,
           headers: { "Content-Type" => "application/json", "X-Hub-Id" => @hub.id.to_s }
    end
    assert_response :forbidden
  end

  test "déplacer une to-do vers une autre liste, puis vers les Tâches libres" do
    r = tache("Greffer")
    row = MyTasks.ligne(r)
    assert row[:deplacable]
    assert_equal "list:#{@selected_list.id}", row[:place]

    patch "/api/v1/my/tasks/#{r.id}/move", params: { destination: "list:#{@other_list.id}" }.to_json, headers: request_headers
    assert_response :success
    assert_equal @other_list.id, r.reload.parent_id
    assert_equal "Verger › Récolte", corps.dig("my_task", "place")

    patch "/api/v1/my/tasks/#{r.id}/move", params: { destination: "project:#{@projet.id}" }.to_json, headers: request_headers
    assert_response :success
    assert r.reload.parent.recordable.loose?
  end

  test "déplacer vers une destination hors table (autre hub) : 422 move_refused, rien ne bouge" do
    elsewhere = hubs(:catalunya)
    project_elsewhere = Current.set(user: @me, hub: elsewhere) do
      p = Project.create!(hub: elsewhere, name: "Altres", kind: "circle", creator: @me)
      p.project_memberships.create!(user: @me)
      p.install_tool!(kind: "todoset", name: "Tasques", creator: @me)
      p
    end
    list_elsewhere = Recording.compose!(bucket: project_elsewhere, creator: @me, parent: project_elsewhere.tools.find_by(kind: "todoset").root_recording,
                                        recordable: Todolist.new, title: "Llista")
    r = tache("Pailler")

    patch "/api/v1/my/tasks/#{r.id}/move", params: { destination: "list:#{list_elsewhere.id}" }.to_json, headers: request_headers
    assert_response :unprocessable_content
    assert_equal "move_refused", corps.dig("error", "code")
    assert_equal @selected_list.id, r.reload.parent_id
  end

  test "une sous-tâche de carte ne se déplace pas d'ici" do
    card = Recording.compose!(bucket: @projet, creator: @me, recordable: Card.new, title: "Carte")
    r = tache("Sur la carte", liste: card)
    assert_not MyTasks.ligne(r)[:deplacable]
    patch "/api/v1/my/tasks/#{r.id}/move", params: { destination: "list:#{@other_list.id}" }.to_json, headers: request_headers
    assert_response :unprocessable_content
  end

  test "la to-do d'un hub où je ne suis pas : introuvable" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    elsewhere.memberships.create!(user: @other_one, role: "admin")
    r = Current.set(user: @other_one, hub: elsewhere) do
      p = Project.create!(hub: elsewhere, name: "Ailleurs", kind: "circle", creator: @other_one)
      t = p.install_tool!(kind: "todoset", name: "À faire", creator: @other_one).root_recording
      l = Recording.compose!(bucket: p, creator: @other_one, parent: t, recordable: Todolist.new, title: "L")
      Recording.compose!(bucket: p, creator: @other_one, parent: l, recordable: Todo.new, title: "Pas à moi")
    end
    patch "/api/v1/my/tasks/#{r.id}/move", params: { destination: "list:#{@other_list.id}" }.to_json, headers: request_headers
    assert_response :not_found
  end
end
