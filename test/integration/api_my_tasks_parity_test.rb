require "test_helper"

# « Mes tâches » v2 : ce que l'API donne pour que l'écran React garde TOUT ce que montrait la page v1 avant
# sa redirection (pastilles des assignés, table et colonne d'une carte, pôle du projet, contenant de la ligne,
# « Voir le message » d'un rappel gardé de côté, date d'achèvement des terminées). Chaque règle est lue sur le
# corps de la réponse, pas sur son nom.
class ApiMyTasksParityTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @hub.ensure_default_poles!
    @pole = @hub.poles.find { |p| p.canonical_key == "nursery" }
    @projet = Project.create!(hub: @hub, name: "Pépinière nord", kind: "circle", creator: @me, pole: @pole)
    @projet.project_memberships.create!(user: @me)
    @projet.project_memberships.create!(user: @other_one)
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @me).root_recording
    @selected_list = Recording.compose!(bucket: @projet, creator: @me, parent: @todoset, recordable: Todolist.new, title: "Semis")
    sign_in_as @me
  end

  def read(path = "")
    get "/api/v1/my/tasks#{path}"
    assert_response :success
    JSON.parse(response.body)["my_tasks"]
  end

  def tache(title, assigned: [ @me ], liste: @selected_list, projet: @projet)
    r = Recording.compose!(bucket: projet, creator: @me, parent: liste, recordable: Todo.new, title: title)
    assigned.each { |u| TodoAssignment.create!(todo: r.recordable, user: u, assigner: @me) }
    r
  end

  test "chaque ligne porte ses assignés (prénom en pastille), son pôle teinté et son contenant" do
    tache("Semer les courges", assigned: [ @me, @other_one ])
    row = read["taches"].find { _1["title"] == "Semer les courges" }

    assert_equal [ [ @me.id, @me.full_name, @me.display_name ], [ @other_one.id, @other_one.full_name, @other_one.display_name ] ].sort,
                 row["assignees"].map { [ _1["id"], _1["name"], _1["short"] ] }.sort
    assert_equal "nursery", row.dig("pole", "key")
    assert_equal @pole.label, row.dig("pole", "label")
    assert_equal "#ef9b0d", row.dig("pole", "color")
    assert_match(/\A#\h{6}\z/, row.dig("pole", "ink"))
    assert_equal [ @selected_list.id, "Semis", "/projects/#{@projet.id}/todolists/#{@selected_list.id}" ], row["lieu"].values_at("id", "title", "url")
    assert_equal "/projects/#{@projet.id}/todos/#{row["id"]}", row["lien"]
    assert_equal false, row["carte"]
  end

  test "un projet sans pôle a la teinte par défaut" do
    without = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @me)
    without.project_memberships.create!(user: @me)
    set = without.install_tool!(kind: "todoset", name: "À faire", creator: @me).root_recording
    list = Recording.compose!(bucket: without, creator: @me, parent: set, recordable: Todolist.new, title: "Divers")
    tache("Ranger", liste: list, projet: without)
    row = read["taches"].find { _1["title"] == "Ranger" }
    assert_equal [ "default", "#5b5781" ], row["pole"].values_at("key", "color")
  end

  test "une carte dit sa colonne et son tableau, et se range sous « Table de cartes »" do
    table = @projet.install_tool!(kind: "card_table", name: "Tableau", creator: @me).root_recording
    column = table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).first
    card = Recording.compose!(bucket: @projet, creator: @me, parent: column, recordable: Card.new, title: "Fiche du pommier")
    card.recordable.assignee_ids = [ @me.id ]

    row = read["taches"].find { _1["title"] == "Fiche du pommier" }
    assert row["carte"]
    assert_equal column.recordable.display_name, row["colonne"]
    assert_equal table.id, row.dig("lieu", "id")
    assert_equal false, row["completable"], "une carte n'a pas de case"
    assert_equal "/projects/#{@projet.id}/cards/#{card.id}", row["lien"]
  end

  test "un rappel né d'un message gardé de côté porte l'id de la garde, un rappel ordinaire non" do
    project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @me)
    project.project_memberships.create!(user: @me)
    channel = project.install_tool!(kind: "campfire", name: "Chat", creator: @me).root_recording
    message = channel.recordable.lines.create!(creator: @other_one, body: "Peux-tu commander les poiriers ?")
    guard = SavedMessage.keep!(@me, @hub, message)
    reminder = PersonalReminder.create!(user: @me, hub: @hub, title: "Commander les poiriers")
    guard.update!(personal_reminder: reminder)
    PersonalReminder.create!(user: @me, hub: @hub, title: "Sans message")

    reminders = read["reminders"].index_by { _1["title"] }
    assert_equal guard.id, reminders["Commander les poiriers"]["saved_message_id"]
    assert_nil reminders["Sans message"]["saved_message_id"]
  end

  test "terminées : la date d'achèvement d'un rappel et d'une tâche est dite, et un rappel terminé se rouvre" do
    r = tache("Greffer")
    r.recordable.complete!(by: @me)
    reminder = PersonalReminder.create!(user: @me, hub: @hub, title: "Appeler", completed_at: Time.current)

    body = read("/completed")
    assert body["taches"].find { _1["id"] == r.id }["completed_at"].present?
    assert body["reminders"].find { _1["id"] == reminder.id }["completed_at"].present?

    patch "/api/v1/my/reminders/#{reminder.id}", params: { personal_reminder: { completed: false } }.to_json,
          headers: { "Content-Type" => "application/json", "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_nil reminder.reload.completed_at
    assert_includes read["reminders"].map { _1["id"] }, reminder.id
  end

  test "assignées par moi : chaque tâche porte son pôle, son contenant et sa date d'achèvement une fois faite" do
    done = tache("Pailler", assigned: [ @other_one ])
    done.recordable.complete!(by: @other_one)
    tache("Biner", assigned: [ @other_one ])

    body = read("/delegated")
    open = body["groupes"].first["taches"].first
    assert_equal [ "nursery", "Semis" ], [ open.dig("pole", "key"), open.dig("lieu", "title") ]
    finished = body["terminees"].first["taches"].first
    assert finished["completed_at"].present?
    assert_equal "Pailler", finished["title"]
  end
end
