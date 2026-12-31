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
    @projet = create_project("Cercle IT")
    @board = outil(@projet, "message_board")
    @todoset = outil(@projet, "todoset")
    @schedule = outil(@projet, "schedule")
    @selected_list = Recording.compose!(bucket: @projet, creator: @me, parent: @todoset, title: "Liste", recordable: Todolist.new)
  end

  def create_project(name, membres: [ @me ], createur: @other_one, access: "invite_only", hub: @hub)
    Current.set(user: createur, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: createur, access: access)
      ([ createur ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p
    end
  end

  def outil(project, kind)
    Current.set(user: project.creator, hub: project.hub) { project.install_tool!(kind: kind, creator: project.creator).root_recording }
  end

  def publish(title, il_y_a:, projet: @projet, parent: @board, acteur: @me)
    Current.set(user: acteur, hub: projet.hub) do
      r = Recording.compose!(bucket: projet, creator: acteur, parent: parent, title: title, recordable: Message.new(body: "Corps de #{title}"))
      r.update_columns(created_at: il_y_a.ago)
      r
    end
  end

  def tache(title, terminee_il_y_a: nil)
    Recording.compose!(bucket: @projet, creator: @me, parent: @selected_list, title: title,
                       recordable: Todo.new(completed: terminee_il_y_a.present?, completed_at: terminee_il_y_a&.ago,
                                            completer: (@me if terminee_il_y_a)))
  end

  def evenement(title, il_y_a: nil, dans: nil, annule: false)
    start = il_y_a ? il_y_a.ago : dans.from_now
    entry = ScheduleEntry.new(starts_at: start, ends_at: start + 1.hour, cancelled_at: (Time.current if annule))
    Recording.compose!(bucket: @projet, creator: @me, parent: @schedule, title: title, recordable: entry)
    entry
  end

  def pointer(hours, il_y_a_jours: 1, user: @me, projet: @projet)
    Recording.compose!(bucket: projet, creator: user, parent: nil, title: "Pointage",
                       recordable: Timesheet.new(user: user, hours: hours, worked_on: Date.current - il_y_a_jours, billable: false))
  end

  def read(**params)
    get "/api/v1/my/hub/essentials", params: params
    assert_response :success
    JSON.parse(response.body)["hub_essentiel"]
  end

  def read_project(project, **params)
    get "/api/v1/my/projects/#{project.id}/essentials", params: params
    assert_response :success
    JSON.parse(response.body)["project_essentiel"]
  end

  test "l'essentiel de la période : messages, événements tenus, tâches terminées, heures, sans le bruit" do
    publish("Nouvelles de la semaine", il_y_a: 2.days)
    publish("Vieille annonce", il_y_a: 20.days)
    tache("Tâche terminée hier", terminee_il_y_a: 1.day)
    tache("Tâche seulement créée")
    past = evenement("Réunion d'équipe", il_y_a: 3.days)
    past.schedule_entry_participants.create!(user: @other_one)
    evenement("Réunion annulée", il_y_a: 2.days, annule: true)
    evenement("Réunion à venir", dans: 2.days)
    pointer(3.5)
    pointer(2, user: @other_one)

    body = read
    assert_equal 7, body["periode"]
    assert_equal [ 7, 14, 30 ], body["periodes"]
    assert_equal false, body["vide"]
    assert_equal({ "messages" => 1, "evenements" => 1, "taches" => 1, "heures" => 5.5, "personnes_heures" => 2 },
                 body["compteurs"].slice("messages", "evenements", "taches", "heures", "personnes_heures"))

    assert_equal [ "Nouvelles de la semaine" ], body["messages"].map { _1["titre"] }
    msg = body["messages"].sole
    assert_equal "Cercle IT", msg.dig("projet", "name")
    assert_equal @me.display_name, msg.dig("auteur", "name")
    assert_equal({ "app" => "/projects/#{@projet.id}/messages/#{msg["recording_id"]}" }, msg["lien"])

    event = body["evenements"].sole
    assert_equal "Réunion d'équipe", event["titre"]
    assert_equal [ @other_one.display_name ], event["personnes"].map { _1["name"] }
    assert_equal false, event["presents"], "des invités, pas des présents"

    group = body["taches"].sole
    assert_equal "Cercle IT", group.dig("projet", "name")
    assert_equal [ "Tâche terminée hier" ], group["taches"].map { _1["titre"] }
    assert_equal @me.display_name, group["taches"].first.dig("par", "name")

    assert_equal 2, body["heures"].size
    assert_equal [ 3.5, 2.0 ], body["heures"].map { _1["heures"] }
    assert_equal "Cercle IT", body["heures"].first["projets"].sole["name"]
  end

  test "la période élargit la fenêtre, une période inconnue retombe sur 7 jours" do
    publish("Vieille annonce", il_y_a: 20.days)
    assert_equal true, read(period: 7)["vide"]
    body = read(period: 30)
    assert_equal 30, body["periode"]
    assert_equal [ "Vieille annonce" ], body["messages"].map { _1["titre"] }
    assert_equal 7, read(period: 365)["periode"]
    get "/api/v1/my/hub/essentials", params: { period: [ "30" ] }
    assert_response :success
    assert_equal 7, JSON.parse(response.body).dig("hub_essentiel", "periode")
  end

  test "filtre par projet et par personne, et les choix des filtres" do
    other = create_project("Haie vive")
    publish("Ici", il_y_a: 1.day)
    publish("Là-bas", il_y_a: 1.day, projet: other, parent: outil(other, "message_board"), acteur: @other_one)

    all = read
    assert_equal [ "Ici", "Là-bas" ], all["messages"].map { _1["titre"] }.sort
    assert_includes all["projets"].map { _1["name"] }, "Haie vive"
    assert_includes all["personnes"].map { _1["id"] }, @other_one.id

    assert_equal [ "Là-bas" ], read(project_id: other.id)["messages"].map { _1["titre"] }
    assert_equal({ "project_id" => other.id, "person_id" => nil }, read(project_id: other.id)["filtres"])
    assert_equal [ "Là-bas" ], read(person_id: @other_one.id)["messages"].map { _1["titre"] }
  end

  test "un filtre projet fermé, une personne d'un autre hub ou un filtre non scalaire est ignoré" do
    closed = create_project("Standard fermé", membres: [])
    publish("Secret", il_y_a: 1.day, projet: closed, parent: outil(closed, "message_board"), acteur: @other_one)
    publish("Visible", il_y_a: 1.day)
    body = read(project_id: closed.id)
    assert_nil body.dig("filtres", "project_id")
    assert_equal [ "Visible" ], body["messages"].map { _1["titre"] }
    assert_not_includes response.body, "Standard fermé"

    foreign = User.create!(full_name: "Camille Etrangere", email_address: "camille.etrangere@exemple.org", password: "secret-123456")
    assert_nil read(person_id: foreign.id).dig("filtres", "person_id")

    get "/api/v1/my/hub/essentials", params: { project_id: [ @projet.id ] }
    assert_response :success
  end

  test "un projet sur invitation dont je ne suis pas membre reste invisible, un autre hub aussi" do
    closed = create_project("Projet secret", membres: [])
    publish("Message confidentiel", il_y_a: 1.day, projet: closed, parent: outil(closed, "message_board"), acteur: @other_one)
    elsewhere = hubs(:catalunya)
    other_hub = create_project("Huerta", hub: elsewhere, membres: [])
    publish("Message d'ailleurs", il_y_a: 1.day, projet: other_hub, parent: outil(other_hub, "message_board"), acteur: @other_one)

    read(period: 30)
    assert_not_includes response.body, "Message confidentiel"
    assert_not_includes response.body, "Projet secret"
    assert_not_includes response.body, "Message d'ailleurs"
    assert_not_includes response.body, "Huerta"
  end

  test "l'essentiel d'un projet est borné à ce projet" do
    other = create_project("Haie vive")
    publish("Ici", il_y_a: 1.day)
    publish("Là-bas", il_y_a: 1.day, projet: other, parent: outil(other, "message_board"))
    pointer(1, projet: other)

    body = read_project(@projet)
    assert_equal [ "Ici" ], body["messages"].map { _1["titre"] }
    assert_equal true, body["heures"].empty?
    assert_equal @projet.id, body.dig("projet", "id")
    assert_equal true, body.dig("onglets", "messages")
    assert_equal 14, read_project(@projet, period: 14)["periode"]
  end

  test "projet sur invitation dont je ne suis pas, corbeille, gabarit, Builder : 404" do
    closed = create_project("Standard fermé", membres: [])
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
    [ "/api/v1/my/hub/essentials", "/api/v1/my/projects/#{@projet.id}/essentials", "/api/v1/my/projects/0/essentials" ].each do |path|
      get path, headers: { "Authorization" => "Bearer #{token}" }
      assert_response :forbidden, path
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    end

    reset!
    get "/api/v1/my/hub/essentials"
    assert_response :unauthorized
    get "/api/v1/my/projects/#{@projet.id}/essentials"
    assert_response :unauthorized
  end
end
