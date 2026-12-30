require "test_helper"

# « Mes tâches » v2 : ce que l'API donne pour que l'écran React garde TOUT ce que montrait la page v1 avant
# sa redirection (pastilles des assignés, table et colonne d'une carte, pôle du projet, contenant de la ligne,
# « Voir le message » d'un rappel gardé de côté, date d'achèvement des terminées). Chaque règle est lue sur le
# corps de la réponse, pas sur son nom.
class ApiMyTasksPariteTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @hub.ensure_default_poles!
    @pole = @hub.poles.find { |p| p.canonical_key == "nursery" }
    @projet = Project.create!(hub: @hub, name: "Pépinière nord", kind: "circle", creator: @moi, pole: @pole)
    @projet.project_memberships.create!(user: @moi)
    @projet.project_memberships.create!(user: @autre)
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @moi).root_recording
    @liste = Recording.compose!(bucket: @projet, creator: @moi, parent: @todoset, recordable: Todolist.new, title: "Semis")
    sign_in_as @moi
  end

  def lire(chemin = "")
    get "/api/v1/my/tasks#{chemin}"
    assert_response :success
    JSON.parse(response.body)["my_tasks"]
  end

  def tache(titre, assignes: [ @moi ], liste: @liste, projet: @projet)
    r = Recording.compose!(bucket: projet, creator: @moi, parent: liste, recordable: Todo.new, title: titre)
    assignes.each { |u| TodoAssignment.create!(todo: r.recordable, user: u, assigner: @moi) }
    r
  end

  test "chaque ligne porte ses assignés (prénom en pastille), son pôle teinté et son contenant" do
    tache("Semer les courges", assignes: [ @moi, @autre ])
    ligne = lire["taches"].find { _1["title"] == "Semer les courges" }

    assert_equal [ [ @moi.id, @moi.full_name, @moi.display_name ], [ @autre.id, @autre.full_name, @autre.display_name ] ].sort,
                 ligne["assignees"].map { [ _1["id"], _1["name"], _1["short"] ] }.sort
    assert_equal "nursery", ligne.dig("pole", "key")
    assert_equal @pole.label, ligne.dig("pole", "label")
    assert_equal "#ef9b0d", ligne.dig("pole", "color")
    assert_match(/\A#\h{6}\z/, ligne.dig("pole", "ink"))
    assert_equal [ @liste.id, "Semis", "/projects/#{@projet.id}/todolists/#{@liste.id}" ], ligne["lieu"].values_at("id", "title", "url")
    assert_equal "/projects/#{@projet.id}/todos/#{ligne["id"]}", ligne["lien"]
    assert_equal false, ligne["carte"]
  end

  test "un projet sans pôle a la teinte par défaut" do
    sans = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @moi)
    sans.project_memberships.create!(user: @moi)
    set = sans.install_tool!(kind: "todoset", name: "À faire", creator: @moi).root_recording
    liste = Recording.compose!(bucket: sans, creator: @moi, parent: set, recordable: Todolist.new, title: "Divers")
    tache("Ranger", liste: liste, projet: sans)
    ligne = lire["taches"].find { _1["title"] == "Ranger" }
    assert_equal [ "default", "#5b5781" ], ligne["pole"].values_at("key", "color")
  end

  test "une carte dit sa colonne et son tableau, et se range sous « Table de cartes »" do
    table = @projet.install_tool!(kind: "card_table", name: "Tableau", creator: @moi).root_recording
    colonne = table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).first
    carte = Recording.compose!(bucket: @projet, creator: @moi, parent: colonne, recordable: Card.new, title: "Fiche du pommier")
    carte.recordable.assignee_ids = [ @moi.id ]

    ligne = lire["taches"].find { _1["title"] == "Fiche du pommier" }
    assert ligne["carte"]
    assert_equal colonne.recordable.display_name, ligne["colonne"]
    assert_equal table.id, ligne.dig("lieu", "id")
    assert_equal false, ligne["completable"], "une carte n'a pas de case"
    assert_equal "/projects/#{@projet.id}/cards/#{carte.id}", ligne["lien"]
  end

  test "un rappel né d'un message gardé de côté porte l'id de la garde, un rappel ordinaire non" do
    projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @moi)
    projet.project_memberships.create!(user: @moi)
    salon = projet.install_tool!(kind: "campfire", name: "Chat", creator: @moi).root_recording
    message = salon.recordable.lines.create!(creator: @autre, body: "Peux-tu commander les poiriers ?")
    garde = SavedMessage.keep!(@moi, @hub, message)
    rappel = PersonalReminder.create!(user: @moi, hub: @hub, title: "Commander les poiriers")
    garde.update!(personal_reminder: rappel)
    PersonalReminder.create!(user: @moi, hub: @hub, title: "Sans message")

    rappels = lire["rappels"].index_by { _1["title"] }
    assert_equal garde.id, rappels["Commander les poiriers"]["saved_message_id"]
    assert_nil rappels["Sans message"]["saved_message_id"]
  end

  test "terminées : la date d'achèvement d'un rappel et d'une tâche est dite, et un rappel terminé se rouvre" do
    r = tache("Greffer")
    r.recordable.complete!(by: @moi)
    rappel = PersonalReminder.create!(user: @moi, hub: @hub, title: "Appeler", completed_at: Time.current)

    corps = lire("/completed")
    assert corps["taches"].find { _1["id"] == r.id }["completed_at"].present?
    assert corps["rappels"].find { _1["id"] == rappel.id }["completed_at"].present?

    patch "/api/v1/my/reminders/#{rappel.id}", params: { personal_reminder: { completed: false } }.to_json,
          headers: { "Content-Type" => "application/json", "Origin" => "http://www.example.com", "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    assert_nil rappel.reload.completed_at
    assert_includes lire["rappels"].map { _1["id"] }, rappel.id
  end

  test "assignées par moi : chaque tâche porte son pôle, son contenant et sa date d'achèvement une fois faite" do
    fait = tache("Pailler", assignes: [ @autre ])
    fait.recordable.complete!(by: @autre)
    tache("Biner", assignes: [ @autre ])

    corps = lire("/delegated")
    ouverte = corps["groupes"].first["taches"].first
    assert_equal [ "nursery", "Semis" ], [ ouverte.dig("pole", "key"), ouverte.dig("lieu", "title") ]
    terminee = corps["terminees"].first["taches"].first
    assert terminee["completed_at"].present?
    assert_equal "Pailler", terminee["title"]
  end
end
