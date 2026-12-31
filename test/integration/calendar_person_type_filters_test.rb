require "test_helper"

# #821 — le calendrier général filtre par PERSONNE et par TYPE, comme Basecamp.
# Il ne savait dire que « moi » ou « tout le monde » : voir la semaine de
# quelqu'un d'autre obligeait à passer par le rapport d'assignations, qui ne
# montre pas les événements. Et « quoi afficher » n'offrait que « événements » ou
# « événements + tâches » — jamais les tâches seules.
class CalendarPersonTypeFiltersTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Cursus 2026-2027", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other_one)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: set, recordable: Todolist.new, title: "Sprint")

    # L'événement est à MOI, la tâche est à L'AUTRE : chaque filtre doit trancher.
    @event = evenement("Atelier taille", participants: [ @user ])
    @task = tache("Commander les greffons", assignees: [ @other_one ])
  end

  # ── Filtre par personne ─────────────────────────────────────────────────
  test "le filtre par personne montre les événements dont elle est participante" do
    other_event = evenement("Réunion Louis", participants: [ @other_one ])

    get calendar_path(view: "calendar", person_id: @other_one.id, show: "events", ancienne: 1)
    assert_response :success
    assert_match other_event.title, response.body
    assert_no_match(/Atelier taille/, grille)
  end

  # 2026-10-28 — « Voir l'agenda de… » se cherche (`select-search`). Chaque
  # option porte son avatar et un texte cherché plus large que le prénom ; une
  # personne sans nom s'affiche par son e-mail, atténuée, sans que la donnée
  # change.
  test "le choix de la personne porte de quoi chercher et dessiner l'avatar" do
    @other_one.update!(first_name: "Louis", last_name: "Berger")
    without_name = User.create!(email_address: "sans.nom@example.org", password: "secret-123456", first_name: nil, last_name: nil)
    without_name.memberships.create!(hub: @hub, role: "member")

    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    field = Nokogiri::HTML(response.body).at_css("[data-testid=calendar-person-field]")
    assert_equal "select-search", field["data-controller"]

    louis = field.at_css("option[value='#{@other_one.id}']")
    assert_equal "Louis", louis.text
    assert_includes louis["data-search"], "Berger"
    assert louis["data-initial"].present?
    assert louis["data-color"].present?
    assert_nil louis["data-muted"]

    mail = field.at_css("option[value='#{without_name.id}']")
    assert_equal "sans.nom@example.org", mail.text
    assert_equal "true", mail["data-muted"]
    assert_nil without_name.reload.first_name, "la donnée n'est pas touchée"

    assert field.at_css("option[value=''][data-placeholder]"), "l'invite n'est pas un choix"
  end

  test "le filtre par personne montre les tâches datées qui lui sont assignées" do
    mine = tache("Tailler les fruitiers", assignees: [ @user ])

    get calendar_path(view: "calendar", person_id: @other_one.id, show: "events_tasks", ancienne: 1)
    assert_match @task.title, response.body
    assert_no_match(/Tailler les fruitiers/, response.body)

    get calendar_path(view: "calendar", person_id: @user.id, show: "events_tasks", ancienne: 1)
    assert_match mine.title, response.body
    assert_no_match(/Commander les greffons/, response.body)
  end

  test "une personne d'un autre hub est ignorée plutôt qu'honorée" do
    foreign = User.create!(email_address: "fora@exemple.cat", password: "password", kind: "human")
    Membership.create!(user: foreign, hub: hubs(:catalunya), role: "member")

    get calendar_path(view: "calendar", person_id: foreign.id, show: "events", ancienne: 1)
    assert_response :success
    # Filtre ignoré : l'écran reste celui de « tout le monde », il ne se vide pas.
    assert_match @event.title, response.body
  end

  # ── Filtre par type ─────────────────────────────────────────────────────
  test "les trois lectures : événements, tâches, les deux" do
    get calendar_path(view: "calendar", show: "events", ancienne: 1)
    assert_match @event.title, response.body
    assert_no_match(/Commander les greffons/, response.body)

    get calendar_path(view: "calendar", show: "tasks", ancienne: 1)
    assert_match @task.title, response.body
    assert_no_match(/Atelier taille/, grille)

    get calendar_path(view: "calendar", show: "events_tasks", ancienne: 1)
    assert_match @event.title, response.body
    assert_match @task.title, response.body
  end

  # ── Les filtres se combinent, et survivent au changement de mois ────────
  test "personne et type se combinent avec le filtre projet" do
    other_project = Project.create!(hub: @hub, name: "Autre projet", kind: "circle", creator: @user)
    other_project.project_memberships.create!(user: @user)
    other_project.project_memberships.create!(user: @other_one)
    sched = other_project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    elsewhere = Recording.compose!(bucket: other_project, creator: @user, parent: sched,
                                  recordable: ScheduleEntry.new(starts_at: Date.current.noon, all_day: true),
                                  title: "Réunion ailleurs")
    elsewhere.recordable.participants << @other_one

    get calendar_path(view: "calendar", person_id: @other_one.id, show: "events", project_ids: [ @project.id ], ancienne: 1)
    assert_no_match(/Réunion ailleurs/, grille, "le filtre projet doit continuer de mordre")
    assert_no_match(/Atelier taille/, grille, "…et le filtre personne aussi")
  end

  test "les filtres voyagent dans les liens de navigation de mois" do
    get calendar_path(view: "calendar", person_id: @other_one.id, show: "tasks", ancienne: 1)
    assert_response :success
    following = (Date.current.beginning_of_month >> 1).strftime("%Y-%m")

    links = css_select("a[href*='month=#{following}']").map { |a| a["href"] }
    assert links.any?, "le lien du mois suivant doit exister"
    assert links.any? { |h| h.include?("person_id=#{@other_one.id}") && h.include?("show=tasks") },
      "changer de mois ne doit pas effacer les filtres : #{links.inspect}"
  end

  # ── Les deux commandes ne se disputent pas ──────────────────────────────
  test "choisir une personne éteint « Moi », et réciproquement" do
    get calendar_path(view: "calendar", scope: "mine", person_id: @other_one.id, show: "events", ancienne: 1)
    # La personne l'emporte : on voit ce que suit @autre, et non l'intersection
    # des deux — qui, ici, serait vide et donnerait un écran vide inexplicable.
    assert_no_match(/Atelier taille/, grille)

    # Et le lien « Moi » proposé par la page efface bien la personne.
    assert_select "a[href*='scope=mine']" do |links|
      assert links.any? { |a| !a["href"].include?("person_id") }, "le lien « Moi » doit effacer person_id"
    end
  end

  # ── Le flux iCal honore les mêmes paramètres ────────────────────────────
  test "le flux iCal honore la personne et le type" do
    token = @user.signed_id(purpose: :calendar_feed)

    get calendar_feed_path(token: token, hub_id: @hub.id, person_id: @other_one.id, show: "events_tasks")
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
    nodes = css_select("[data-testid=calendar-grid]")
    assert nodes.any?, "la grille du calendrier doit être rendue pour qu'une absence y veuille dire quelque chose"
    nodes.map(&:to_s).join
  end

  def evenement(title, participants: [])
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: Date.current.noon, all_day: true),
                             title: title)
    participants.each { |u| rec.recordable.participants << u }
    rec
  end

  def tache(title, assignees: [])
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                             recordable: Todo.new(due_on: Date.current), title: title)
    assignees.each { |u| rec.recordable.assignees << u }
    rec
  end
end
