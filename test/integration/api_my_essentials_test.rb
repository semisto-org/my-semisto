require "test_helper"

# v2, « L'essentiel » (GET /api/v1/my/hub/essentials et
# GET /api/v1/my/projects/:id/essentials), v1 `activity#index` et
# `projects/activity#show`. Ce que ce banc gèle :
# - le contenu de la v1 : messages publiés, événements tenus (qui y était),
#   tâches terminées par projet, heures par personne, sans le bruit ;
# - la période (7, 14, 30 jours, 7 sinon) et les filtres projet et personne ;
# - l'accès : un projet sur invitation dont je ne suis pas ne se lit jamais
#   (ni son contenu, ni son nom dans les choix), un autre hub non plus ;
# - un jeton sans `projecto` : 403 ; sans session : 401.
class ApiMyEssentialsTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.now.change(hour: 12)
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
    sign_in_as @me
    post switch_hub_path(@hub)
    @project = create_project("Cercle IT")
    @board = tool(@project, "message_board")
    @todoset = tool(@project, "todoset")
    @schedule = tool(@project, "schedule")
    @selected_list = Recording.compose!(bucket: @project, creator: @me, parent: @todoset, title: "Liste", recordable: Todolist.new)
  end

  def create_project(name, members: [ @me ], creator: @other_one, access: "invite_only", hub: @hub)
    Current.set(user: creator, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: creator, access: access)
      ([ creator ] + members).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p
    end
  end

  def tool(project, kind)
    Current.set(user: project.creator, hub: project.hub) { project.install_tool!(kind: kind, creator: project.creator).root_recording }
  end

  def publish(title, il_y_a:, project: @project, parent: @board, actor: @me)
    Current.set(user: actor, hub: project.hub) do
      r = Recording.compose!(bucket: project, creator: actor, parent: parent, title: title, recordable: Message.new(body: "Corps de #{title}"))
      r.update_columns(created_at: il_y_a.ago)
      r
    end
  end

  def task(title, terminee_il_y_a: nil)
    Recording.compose!(bucket: @project, creator: @me, parent: @selected_list, title: title,
                       recordable: Todo.new(completed: terminee_il_y_a.present?, completed_at: terminee_il_y_a&.ago,
                                            completer: (@me if terminee_il_y_a)))
  end

  def event(title, il_y_a: nil, within: nil, canceled: false)
    start = il_y_a ? il_y_a.ago : within.from_now
    entry = ScheduleEntry.new(starts_at: start, ends_at: start + 1.hour, cancelled_at: (Time.current if canceled))
    Recording.compose!(bucket: @project, creator: @me, parent: @schedule, title: title, recordable: entry)
    entry
  end

  def pointer(hours, il_y_a_jours: 1, user: @me, project: @project)
    Recording.compose!(bucket: project, creator: user, parent: nil, title: "Pointage",
                       recordable: Timesheet.new(user: user, hours: hours, worked_on: Date.current - il_y_a_jours, billable: false))
  end

  def read(**params)
    get "/api/v1/my/hub/essentials", params: params
    assert_response :success
    JSON.parse(response.body)["hub_essentials"]
  end

  def read_project(project, **params)
    get "/api/v1/my/projects/#{project.id}/essentials", params: params
    assert_response :success
    JSON.parse(response.body)["project_essentials"]
  end

  test "l'essentiel de la période : messages, événements tenus, tâches terminées, heures, sans le bruit" do
    publish("Nouvelles de la semaine", il_y_a: 2.days)
    publish("Vieille annonce", il_y_a: 20.days)
    task("Tâche terminée hier", terminee_il_y_a: 1.day)
    task("Tâche seulement créée")
    past = event("Réunion d'équipe", il_y_a: 3.days)
    past.schedule_entry_participants.create!(user: @other_one)
    event("Réunion annulée", il_y_a: 2.days, canceled: true)
    event("Réunion à venir", within: 2.days)
    pointer(3.5)
    pointer(2, user: @other_one)

    body = read
    assert_equal 7, body["period"]
    assert_equal [ 7, 14, 30 ], body["periods"]
    assert_equal false, body["empty"]
    assert_equal({ "messages" => 1, "events" => 1, "tasks" => 1, "hours" => 5.5, "people_hours" => 2 },
                 body["counts"].slice("messages", "events", "tasks", "hours", "people_hours"))

    assert_equal [ "Nouvelles de la semaine" ], body["messages"].map { _1["title"] }
    msg = body["messages"].sole
    assert_equal "Cercle IT", msg.dig("project", "name")
    assert_equal @me.display_name, msg.dig("author", "name")
    assert_equal({ "app" => "/projects/#{@project.id}/messages/#{msg["recording_id"]}" }, msg["link"])

    event = body["events"].sole
    assert_equal "Réunion d'équipe", event["title"]
    assert_equal [ @other_one.display_name ], event["people"].map { _1["name"] }
    assert_equal false, event["attendees"], "des invités, pas des présents"

    group = body["tasks"].sole
    assert_equal "Cercle IT", group.dig("project", "name")
    assert_equal [ "Tâche terminée hier" ], group["tasks"].map { _1["title"] }
    assert_equal @me.display_name, group["tasks"].first.dig("by", "name")

    assert_equal 2, body["hours"].size
    assert_equal [ 3.5, 2.0 ], body["hours"].map { _1["hours"] }
    assert_equal "Cercle IT", body["hours"].first["projects"].sole["name"]
  end

  test "la période élargit la fenêtre, une période inconnue retombe sur 7 jours" do
    publish("Vieille annonce", il_y_a: 20.days)
    assert_equal true, read(period: 7)["empty"]
    body = read(period: 30)
    assert_equal 30, body["period"]
    assert_equal [ "Vieille annonce" ], body["messages"].map { _1["title"] }
    assert_equal 7, read(period: 365)["period"]
    get "/api/v1/my/hub/essentials", params: { period: [ "30" ] }
    assert_response :success
    assert_equal 7, JSON.parse(response.body).dig("hub_essentials", "period")
  end

  test "filtre par projet et par personne, et les choix des filtres" do
    other = create_project("Haie vive")
    publish("Ici", il_y_a: 1.day)
    publish("Là-bas", il_y_a: 1.day, project: other, parent: tool(other, "message_board"), actor: @other_one)

    all = read
    assert_equal [ "Ici", "Là-bas" ], all["messages"].map { _1["title"] }.sort
    assert_includes all["projects"].map { _1["name"] }, "Haie vive"
    assert_includes all["people"].map { _1["id"] }, @other_one.id

    assert_equal [ "Là-bas" ], read(project_id: other.id)["messages"].map { _1["title"] }
    assert_equal({ "project_id" => other.id, "person_id" => nil }, read(project_id: other.id)["filters"])
    assert_equal [ "Là-bas" ], read(person_id: @other_one.id)["messages"].map { _1["title"] }
  end

  test "un filtre projet fermé, une personne d'un autre hub ou un filtre non scalaire est ignoré" do
    closed = create_project("Standard fermé", members: [])
    publish("Secret", il_y_a: 1.day, project: closed, parent: tool(closed, "message_board"), actor: @other_one)
    publish("Visible", il_y_a: 1.day)
    body = read(project_id: closed.id)
    assert_nil body.dig("filters", "project_id")
    assert_equal [ "Visible" ], body["messages"].map { _1["title"] }
    assert_not_includes response.body, "Standard fermé"

    foreign = User.create!(full_name: "Camille Etrangere", email_address: "camille.etrangere@exemple.org", password: "secret-123456")
    assert_nil read(person_id: foreign.id).dig("filters", "person_id")

    get "/api/v1/my/hub/essentials", params: { project_id: [ @project.id ] }
    assert_response :success
  end

  test "un projet sur invitation dont je ne suis pas membre reste invisible, un autre hub aussi" do
    closed = create_project("Projet secret", members: [])
    publish("Message confidentiel", il_y_a: 1.day, project: closed, parent: tool(closed, "message_board"), actor: @other_one)
    elsewhere = hubs(:catalunya)
    other_hub = create_project("Huerta", hub: elsewhere, members: [])
    publish("Message d'ailleurs", il_y_a: 1.day, project: other_hub, parent: tool(other_hub, "message_board"), actor: @other_one)

    read(period: 30)
    assert_not_includes response.body, "Message confidentiel"
    assert_not_includes response.body, "Projet secret"
    assert_not_includes response.body, "Message d'ailleurs"
    assert_not_includes response.body, "Huerta"
  end

  test "l'essentiel d'un projet est borné à ce projet" do
    other = create_project("Haie vive")
    publish("Ici", il_y_a: 1.day)
    publish("Là-bas", il_y_a: 1.day, project: other, parent: tool(other, "message_board"))
    pointer(1, project: other)

    body = read_project(@project)
    assert_equal [ "Ici" ], body["messages"].map { _1["title"] }
    assert_equal true, body["hours"].empty?
    assert_equal @project.id, body.dig("project", "id")
    assert_equal true, body.dig("tabs", "messages")
    assert_equal 14, read_project(@project, period: 14)["period"]
  end

  test "projet sur invitation dont je ne suis pas, corbeille, gabarit, Builder : 404" do
    closed = create_project("Standard fermé", members: [])
    get "/api/v1/my/projects/#{closed.id}/essentials"
    assert_response :not_found
    assert_not_includes response.body, "Standard fermé"

    discarded = create_project("Jeté")
    discarded.update_columns(status: "trashed")
    template = create_project("Gabarit")
    template.update_columns(is_template: true)
    [ discarded, template ].each do |p|
      get "/api/v1/my/projects/#{p.id}/essentials"
      assert_response :not_found, p.name
    end
  end

  test "un jeton sans projecto : 403 (hub, projet, id inexistant), sans session : 401" do
    reset!
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[network]).raw_token
    [ "/api/v1/my/hub/essentials", "/api/v1/my/projects/#{@project.id}/essentials", "/api/v1/my/projects/0/essentials" ].each do |path|
      get path, headers: { "Authorization" => "Bearer #{token}" }
      assert_response :forbidden, path
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    end

    reset!
    get "/api/v1/my/hub/essentials"
    assert_response :unauthorized
    get "/api/v1/my/projects/#{@project.id}/essentials"
    assert_response :unauthorized
  end
end
