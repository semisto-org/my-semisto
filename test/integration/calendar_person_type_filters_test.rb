require "test_helper"

# #821 — le calendrier général filtre par PERSONNE et par TYPE, comme Basecamp.
# Il ne savait dire que « moi » ou « tout le monde » : voir la semaine de
# quelqu'un d'autre obligeait à passer par le rapport d'assignations, qui ne
# montre pas les événements. Et « quoi afficher » n'offrait que « événements » ou
# « événements + tâches » — jamais les tâches seules.
class CalendarPersonTypeFiltersTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Cursus 2026-2027", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @autre)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @liste = Recording.compose!(bucket: @project, creator: @user, parent: set, recordable: Todolist.new, title: "Sprint")

    # L'événement est à MOI, la tâche est à L'AUTRE : chaque filtre doit trancher.
    @evenement = evenement("Atelier taille", participants: [ @user ])
    @tache = tache("Commander les greffons", assignees: [ @autre ])
  end

  # ── Filtre par personne ─────────────────────────────────────────────────
  test "le filtre par personne montre les événements dont elle est participante" do
    autre_evenement = evenement("Réunion Louis", participants: [ @autre ])

    get calendar_path(view: "calendar", person_id: @autre.id, show: "events", ancienne: 1)
    assert_response :success
    assert_match autre_evenement.title, response.body
    assert_no_match(/Atelier taille/, grille)
  end

  # 2026-10-28 — « Voir l'agenda de… » se cherche (`select-search`). Chaque
  # option porte son avatar et un texte cherché plus large que le prénom ; une
  # personne sans nom s'affiche par son e-mail, atténuée, sans que la donnée
  # change.
  test "le choix de la personne porte de quoi chercher et dessiner l'avatar" do
    @autre.update!(first_name: "Louis", last_name: "Berger")
    sans_nom = User.create!(email_address: "sans.nom@example.org", password: "secret-123456", first_name: nil, last_name: nil)
    sans_nom.memberships.create!(hub: @hub, role: "member")

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    champ = Nokogiri::HTML(response.body).at_css("[data-testid=calendar-person-field]")
    assert_equal "select-search", champ["data-controller"]

    louis = champ.at_css("option[value='#{@autre.id}']")
    assert_equal "Louis", louis.text
    assert_includes louis["data-search"], "Berger"
    assert louis["data-initial"].present?
    assert louis["data-color"].present?
    assert_nil louis["data-muted"]

    mail = champ.at_css("option[value='#{sans_nom.id}']")
    assert_equal "sans.nom@example.org", mail.text
    assert_equal "true", mail["data-muted"]
    assert_nil sans_nom.reload.first_name, "la donnée n'est pas touchée"

    assert champ.at_css("option[value=''][data-placeholder]"), "l'invite n'est pas un choix"
  end

  test "le filtre par personne montre les tâches datées qui lui sont assignées" do
    mienne = tache("Tailler les fruitiers", assignees: [ @user ])

    get calendar_path(view: "calendar", person_id: @autre.id, show: "events_tasks", ancienne: 1)
    assert_match @tache.title, response.body
    assert_no_match(/Tailler les fruitiers/, response.body)

    get calendar_path(view: "calendar", person_id: @user.id, show: "events_tasks", ancienne: 1)
    assert_match mienne.title, response.body
    assert_no_match(/Commander les greffons/, response.body)
  end

  test "une personne d'un autre hub est ignorée plutôt qu'honorée" do
    etranger = User.create!(email_address: "fora@exemple.cat", password: "password", kind: "human")
    Membership.create!(user: etranger, hub: hubs(:catalunya), role: "member")

    get calendar_path(view: "calendar", person_id: etranger.id, show: "events", ancienne: 1)
    assert_response :success
    # Filtre ignoré : l'écran reste celui de « tout le monde », il ne se vide pas.
    assert_match @evenement.title, response.body
  end

  # ── Filtre par type ─────────────────────────────────────────────────────
  test "les trois lectures : événements, tâches, les deux" do
    get calendar_path(view: "calendar", show: "events", ancienne: 1)
    assert_match @evenement.title, response.body
    assert_no_match(/Commander les greffons/, response.body)

    get calendar_path(view: "calendar", show: "tasks", ancienne: 1)
    assert_match @tache.title, response.body
    assert_no_match(/Atelier taille/, grille)

    get calendar_path(view: "calendar", show: "events_tasks", ancienne: 1)
    assert_match @evenement.title, response.body
    assert_match @tache.title, response.body
  end

  # ── Les filtres se combinent, et survivent au changement de mois ────────
  test "personne et type se combinent avec le filtre projet" do
    autre_projet = Project.create!(hub: @hub, name: "Autre projet", kind: "circle", creator: @user)
    autre_projet.project_memberships.create!(user: @user)
    autre_projet.project_memberships.create!(user: @autre)
    sched = autre_projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    ailleurs = Recording.compose!(bucket: autre_projet, creator: @user, parent: sched,
                                  recordable: ScheduleEntry.new(starts_at: Date.current.noon, all_day: true),
                                  title: "Réunion ailleurs")
    ailleurs.recordable.participants << @autre

    get calendar_path(view: "calendar", person_id: @autre.id, show: "events", project_ids: [ @project.id ], ancienne: 1)
    assert_no_match(/Réunion ailleurs/, grille, "le filtre projet doit continuer de mordre")
    assert_no_match(/Atelier taille/, grille, "…et le filtre personne aussi")
  end

  test "les filtres voyagent dans les liens de navigation de mois" do
    get calendar_path(view: "calendar", person_id: @autre.id, show: "tasks", ancienne: 1)
    assert_response :success
    suivant = (Date.current.beginning_of_month >> 1).strftime("%Y-%m")

    liens = css_select("a[href*='month=#{suivant}']").map { |a| a["href"] }
    assert liens.any?, "le lien du mois suivant doit exister"
    assert liens.any? { |h| h.include?("person_id=#{@autre.id}") && h.include?("show=tasks") },
      "changer de mois ne doit pas effacer les filtres : #{liens.inspect}"
  end

  # ── Les deux commandes ne se disputent pas ──────────────────────────────
  test "choisir une personne éteint « Moi », et réciproquement" do
    get calendar_path(view: "calendar", scope: "mine", person_id: @autre.id, show: "events", ancienne: 1)
    # La personne l'emporte : on voit ce que suit @autre, et non l'intersection
    # des deux — qui, ici, serait vide et donnerait un écran vide inexplicable.
    assert_no_match(/Atelier taille/, grille)

    # Et le lien « Moi » proposé par la page efface bien la personne.
    assert_select "a[href*='scope=mine']" do |liens|
      assert liens.any? { |a| !a["href"].include?("person_id") }, "le lien « Moi » doit effacer person_id"
    end
  end

  # ── Le flux iCal honore les mêmes paramètres ────────────────────────────
  test "le flux iCal honore la personne et le type" do
    token = @user.signed_id(purpose: :calendar_feed)

    get calendar_feed_path(token: token, hub_id: @hub.id, person_id: @autre.id, show: "events_tasks")
    assert_response :success
    assert_match "Commander les greffons", response.body
    assert_no_match(/Atelier taille/, response.body)

    get calendar_feed_path(token: token, hub_id: @hub.id, show: "tasks")
    assert_match "Commander les greffons", response.body
    assert_no_match(/Atelier taille/, response.body)

    get calendar_feed_path(token: token, hub_id: @hub.id, show: "events")
    assert_match "Atelier taille", response.body
    assert_no_match(/Commander les greffons/, response.body)
  end

  private

  # #1256 — LES ABSENCES SE MESURENT SUR LA GRILLE, PAS SUR LA PAGE ENTIÈRE.
  #
  # Depuis le bouton flottant « événement en cours », le layout rend le TITRE de
  # l'événement du jour auquel on participe, sur TOUTES les pages de l'app —
  # calendrier compris. Un `assert_no_match` posé sur `response.body` entier
  # mesurait donc le layout autant que le filtre : « Atelier taille » est bien
  # absent de la grille filtrée, et bien présent dans la barre, parce qu'il a
  # lieu aujourd'hui et qu'on y participe. Les deux faits sont justes.
  #
  # Ce qui était trop large, c'est la question. Le sujet de ces bancs est le
  # FILTRE du calendrier : l'oracle se pose sur `[data-testid=calendar-grid]`.
  # Les assertions du flux iCal ne changent pas — il n'a pas de layout.
  def grille
    noeuds = css_select("[data-testid=calendar-grid]")
    assert noeuds.any?, "la grille du calendrier doit être rendue pour qu'une absence y veuille dire quelque chose"
    noeuds.map(&:to_s).join
  end

  def evenement(titre, participants: [])
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: Date.current.noon, all_day: true),
                             title: titre)
    participants.each { |u| rec.recordable.participants << u }
    rec
  end

  def tache(titre, assignees: [])
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @liste,
                             recordable: Todo.new(due_on: Date.current), title: titre)
    assignees.each { |u| rec.recordable.assignees << u }
    rec
  end
end
