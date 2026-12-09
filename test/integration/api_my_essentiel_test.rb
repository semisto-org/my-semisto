require "test_helper"

# v2, « L'essentiel » (GET /api/v1/my/hub/essentiel et
# GET /api/v1/my/projects/:id/essentiel), v1 `activity#index` et
# `projects/activity#show`. Ce que ce banc gèle :
# - le contenu de la v1 : messages publiés, événements tenus (qui y était),
#   tâches terminées par projet, heures par personne, sans le bruit ;
# - la période (7, 14, 30 jours, 7 sinon) et les filtres projet et personne ;
# - l'accès : un projet sur invitation dont je ne suis pas ne se lit jamais
#   (ni son contenu, ni son nom dans les choix), un autre hub non plus ;
# - un jeton sans `projecto` : 403 ; sans session : 401.
class ApiMyEssentielTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.now.change(hour: 12)
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub voit tout
    sign_in_as @moi
    post switch_hub_path(@hub)
    @projet = creer_projet("Cercle IT")
    @board = outil(@projet, "message_board")
    @todoset = outil(@projet, "todoset")
    @schedule = outil(@projet, "schedule")
    @liste = Recording.compose!(bucket: @projet, creator: @moi, parent: @todoset, title: "Liste", recordable: Todolist.new)
  end

  def creer_projet(nom, membres: [ @moi ], createur: @autre, access: "invite_only", hub: @hub)
    Current.set(user: createur, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: createur, access: access)
      ([ createur ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      p
    end
  end

  def outil(projet, kind)
    Current.set(user: projet.creator, hub: projet.hub) { projet.install_tool!(kind: kind, creator: projet.creator).root_recording }
  end

  def publier(titre, il_y_a:, projet: @projet, parent: @board, acteur: @moi)
    Current.set(user: acteur, hub: projet.hub) do
      r = Recording.compose!(bucket: projet, creator: acteur, parent: parent, title: titre, recordable: Message.new(body: "Corps de #{titre}"))
      r.update_columns(created_at: il_y_a.ago)
      r
    end
  end

  def tache(titre, terminee_il_y_a: nil)
    Recording.compose!(bucket: @projet, creator: @moi, parent: @liste, title: titre,
                       recordable: Todo.new(completed: terminee_il_y_a.present?, completed_at: terminee_il_y_a&.ago,
                                            completer: (@moi if terminee_il_y_a)))
  end

  def evenement(titre, il_y_a: nil, dans: nil, annule: false)
    debut = il_y_a ? il_y_a.ago : dans.from_now
    entree = ScheduleEntry.new(starts_at: debut, ends_at: debut + 1.hour, cancelled_at: (Time.current if annule))
    Recording.compose!(bucket: @projet, creator: @moi, parent: @schedule, title: titre, recordable: entree)
    entree
  end

  def pointer(heures, il_y_a_jours: 1, user: @moi, projet: @projet)
    Recording.compose!(bucket: projet, creator: user, parent: nil, title: "Pointage",
                       recordable: Timesheet.new(user: user, hours: heures, worked_on: Date.current - il_y_a_jours, billable: false))
  end

  def lire(**params)
    get "/api/v1/my/hub/essentiel", params: params
    assert_response :success
    JSON.parse(response.body)["hub_essentiel"]
  end

  def lire_projet(projet, **params)
    get "/api/v1/my/projects/#{projet.id}/essentiel", params: params
    assert_response :success
    JSON.parse(response.body)["project_essentiel"]
  end

  test "l'essentiel de la période : messages, événements tenus, tâches terminées, heures, sans le bruit" do
    publier("Nouvelles de la semaine", il_y_a: 2.days)
    publier("Vieille annonce", il_y_a: 20.days)
    tache("Tâche terminée hier", terminee_il_y_a: 1.day)
    tache("Tâche seulement créée")
    passe = evenement("Réunion d'équipe", il_y_a: 3.days)
    passe.schedule_entry_participants.create!(user: @autre)
    evenement("Réunion annulée", il_y_a: 2.days, annule: true)
    evenement("Réunion à venir", dans: 2.days)
    pointer(3.5)
    pointer(2, user: @autre)

    corps = lire
    assert_equal 7, corps["periode"]
    assert_equal [ 7, 14, 30 ], corps["periodes"]
    assert_equal false, corps["vide"]
    assert_equal({ "messages" => 1, "evenements" => 1, "taches" => 1, "heures" => 5.5, "personnes_heures" => 2 },
                 corps["compteurs"].slice("messages", "evenements", "taches", "heures", "personnes_heures"))

    assert_equal [ "Nouvelles de la semaine" ], corps["messages"].map { _1["titre"] }
    msg = corps["messages"].sole
    assert_equal "Cercle IT", msg.dig("projet", "name")
    assert_equal @moi.display_name, msg.dig("auteur", "name")
    assert_equal({ "app" => "/projets/#{@projet.id}/messages/#{msg["recording_id"]}" }, msg["lien"])

    evt = corps["evenements"].sole
    assert_equal "Réunion d'équipe", evt["titre"]
    assert_equal [ @autre.display_name ], evt["personnes"].map { _1["name"] }
    assert_equal false, evt["presents"], "des invités, pas des présents"

    groupe = corps["taches"].sole
    assert_equal "Cercle IT", groupe.dig("projet", "name")
    assert_equal [ "Tâche terminée hier" ], groupe["taches"].map { _1["titre"] }
    assert_equal @moi.display_name, groupe["taches"].first.dig("par", "name")

    assert_equal 2, corps["heures"].size
    assert_equal [ 3.5, 2.0 ], corps["heures"].map { _1["heures"] }
    assert_equal "Cercle IT", corps["heures"].first["projets"].sole["name"]
  end

  test "la période élargit la fenêtre, une période inconnue retombe sur 7 jours" do
    publier("Vieille annonce", il_y_a: 20.days)
    assert_equal true, lire(period: 7)["vide"]
    corps = lire(period: 30)
    assert_equal 30, corps["periode"]
    assert_equal [ "Vieille annonce" ], corps["messages"].map { _1["titre"] }
    assert_equal 7, lire(period: 365)["periode"]
    get "/api/v1/my/hub/essentiel", params: { period: [ "30" ] }
    assert_response :success
    assert_equal 7, JSON.parse(response.body).dig("hub_essentiel", "periode")
  end

  test "filtre par projet et par personne, et les choix des filtres" do
    autre = creer_projet("Haie vive")
    publier("Ici", il_y_a: 1.day)
    publier("Là-bas", il_y_a: 1.day, projet: autre, parent: outil(autre, "message_board"), acteur: @autre)

    tous = lire
    assert_equal [ "Ici", "Là-bas" ], tous["messages"].map { _1["titre"] }.sort
    assert_includes tous["projets"].map { _1["name"] }, "Haie vive"
    assert_includes tous["personnes"].map { _1["id"] }, @autre.id

    assert_equal [ "Là-bas" ], lire(project_id: autre.id)["messages"].map { _1["titre"] }
    assert_equal({ "project_id" => autre.id, "person_id" => nil }, lire(project_id: autre.id)["filtres"])
    assert_equal [ "Là-bas" ], lire(person_id: @autre.id)["messages"].map { _1["titre"] }
  end

  test "un filtre projet fermé, une personne d'un autre hub ou un filtre non scalaire est ignoré" do
    ferme = creer_projet("Standard fermé", membres: [])
    publier("Secret", il_y_a: 1.day, projet: ferme, parent: outil(ferme, "message_board"), acteur: @autre)
    publier("Visible", il_y_a: 1.day)
    corps = lire(project_id: ferme.id)
    assert_nil corps.dig("filtres", "project_id")
    assert_equal [ "Visible" ], corps["messages"].map { _1["titre"] }
    assert_not_includes response.body, "Standard fermé"

    etranger = User.create!(full_name: "Camille Etrangere", email_address: "camille.etrangere@exemple.org", password: "secret-123456")
    assert_nil lire(person_id: etranger.id).dig("filtres", "person_id")

    get "/api/v1/my/hub/essentiel", params: { project_id: [ @projet.id ] }
    assert_response :success
  end

  test "un projet sur invitation dont je ne suis pas membre reste invisible, un autre hub aussi" do
    ferme = creer_projet("Projet secret", membres: [])
    publier("Message confidentiel", il_y_a: 1.day, projet: ferme, parent: outil(ferme, "message_board"), acteur: @autre)
    ailleurs = hubs(:catalunya)
    autre_hub = creer_projet("Huerta", hub: ailleurs, membres: [])
    publier("Message d'ailleurs", il_y_a: 1.day, projet: autre_hub, parent: outil(autre_hub, "message_board"), acteur: @autre)

    lire(period: 30)
    assert_not_includes response.body, "Message confidentiel"
    assert_not_includes response.body, "Projet secret"
    assert_not_includes response.body, "Message d'ailleurs"
    assert_not_includes response.body, "Huerta"
  end

  test "l'essentiel d'un projet est borné à ce projet" do
    autre = creer_projet("Haie vive")
    publier("Ici", il_y_a: 1.day)
    publier("Là-bas", il_y_a: 1.day, projet: autre, parent: outil(autre, "message_board"))
    pointer(1, projet: autre)

    corps = lire_projet(@projet)
    assert_equal [ "Ici" ], corps["messages"].map { _1["titre"] }
    assert_equal true, corps["heures"].empty?
    assert_equal @projet.id, corps.dig("projet", "id")
    assert_equal true, corps.dig("onglets", "messages")
    assert_equal 14, lire_projet(@projet, period: 14)["periode"]
  end

  test "projet sur invitation dont je ne suis pas, corbeille, gabarit, Builder : 404" do
    ferme = creer_projet("Standard fermé", membres: [])
    get "/api/v1/my/projects/#{ferme.id}/essentiel"
    assert_response :not_found
    assert_not_includes response.body, "Standard fermé"

    jete = creer_projet("Jeté")
    jete.update_columns(status: "trashed")
    gabarit = creer_projet("Gabarit")
    gabarit.update_columns(is_template: true)
    builder = creer_projet("Builder")
    builder.update_columns(kind: "builder")
    [ jete, gabarit, builder ].each do |p|
      get "/api/v1/my/projects/#{p.id}/essentiel"
      assert_response :not_found, p.name
    end
  end

  test "un jeton sans projecto : 403 (hub, projet, id inexistant), sans session : 401" do
    reset!
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[network]).raw_token
    [ "/api/v1/my/hub/essentiel", "/api/v1/my/projects/#{@projet.id}/essentiel", "/api/v1/my/projects/0/essentiel" ].each do |chemin|
      get chemin, headers: { "Authorization" => "Bearer #{jeton}" }
      assert_response :forbidden, chemin
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    end

    reset!
    get "/api/v1/my/hub/essentiel"
    assert_response :unauthorized
    get "/api/v1/my/projects/#{@projet.id}/essentiel"
    assert_response :unauthorized
  end
end
