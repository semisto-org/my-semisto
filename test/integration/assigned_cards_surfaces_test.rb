require "test_helper"

# ISC-132 — une carte assignée ou datée rejoint les vues transverses où l'on regarde
# son travail : « Mes tâches » et le calendrier du projet. Avant, elle était un
# cul-de-sac : `CardAssignment` n'était jamais lu par « Mes tâches », et le
# calendrier n'agrégeait que `ScheduleEntry` et `Todo`.
class AssignedCardsSurfacesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    cols = @table.children.where(recordable_type: "CardColumn").active.order(:position, :created_at).to_a
    @triage = cols.find { |c| c.recordable.triage? }
    @done = cols.find { |c| c.recordable.done? }
  end

  def seed_card(title, due_on: nil, assignees: [ @user ], column: @triage)
    rec = Recording.compose!(bucket: @project, creator: @user, parent: column,
                             recordable: Card.new(due_on: due_on), title: title)
    rec.recordable.assignee_ids = assignees.map(&:id) if assignees.any?
    rec
  end

  # ---- « Mes tâches » -------------------------------------------------------

  # #784 — le groupement par échéance a cédé la place à projet → liste ; une
  # carte se range sous « Table de cartes : <colonne> », comme chez eux.
  test "une carte assignée apparaît dans « Mes tâches », sous sa colonne" do
    late   = seed_card("En retard", due_on: Date.current - 2)
    today  = seed_card("Aujourd'hui", due_on: Date.current)
    soon   = seed_card("À venir", due_on: Date.current + 5)
    undated = seed_card("Sans date")

    get my_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=my-tasks-project-name]", text: @project.name
    assert_select "[data-testid=my-tasks-sublist]",
                  text: I18n.t("ui.my_tasks_card_table", colonne: @triage.recordable.display_name)
    # Les quatre cartes sont bien là — vérifiées par leur LIEN, pas par leur
    # titre : « Aujourd'hui » sort échappé du rendu et un `assert_match` naïf
    # mesurerait l'échappement, pas la présence.
    [ late, today, soon, undated ].each { |c| assert_select "a[href=?]", card_path(c) }
    # Chaque ligne de carte est identifiée comme telle et mène à la carte.
    assert_select "[data-testid=my-task][data-kind=card]", 4
    assert_select "a[href=?]", card_path(late), text: "En retard"
  end

  test "une carte n'a pas de case à cocher, mais affiche sa colonne (ISC-122)" do
    card = seed_card("Sans case", due_on: Date.current)
    get my_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=my-task][data-kind=card]" do
      assert_select "[data-testid=my-task-complete]", 0, "une carte ne se coche pas"
    end
    # La colonne dit où en est la carte — elle est devenue le titre du sous-groupe.
    assert_select "[data-testid=my-tasks-sublist]",
                  text: I18n.t("ui.my_tasks_card_table", colonne: @triage.recordable.display_name)
    assert_not card.recordable.done?
  end

  test "une carte passée en colonne « Terminé » quitte « Mes tâches »" do
    card = seed_card("À finir", due_on: Date.current)
    get my_tasks_path(ancienne: 1)
    assert_select "a[href=?]", card_path(card)

    patch card_path(card), params: { card: { card_column_id: @done.id } }
    assert card.reload.recordable.done?
    get my_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "a[href=?]", card_path(card), 0
  end

  test "une carte assignée à quelqu'un d'autre n'apparaît pas dans MES tâches" do
    other = users(:two)
    @project.project_memberships.create!(user: other)
    seed_card("Pas la mienne", due_on: Date.current, assignees: [ other ])
    get my_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=my-task][data-kind=card]", 0
  end

  test "une carte à la corbeille quitte « Mes tâches »" do
    card = seed_card("Jetée", due_on: Date.current)
    card.trash!
    get my_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "a[href=?]", card_path(card), 0
  end

  test "une carte d'un AUTRE hub n'apparaît jamais dans « Mes tâches » (isolation)" do
    other_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @user, hub: other_hub) { |m| m.role = "member" }
    other_project = Project.create!(hub: other_hub, name: "Ailleurs", kind: "circle", creator: @user)
    other_project.project_memberships.create!(user: @user)
    other_table = other_project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    other_column = other_table.children.where(recordable_type: "CardColumn").order(:position).first
    foreign = Recording.compose!(bucket: other_project, creator: @user, parent: other_column,
                                 recordable: Card.new(due_on: Date.current), title: "Carte catalane")
    foreign.recordable.assignee_ids = [ @user.id ]

    get my_tasks_path(ancienne: 1) # toujours dans le hub Wallonie
    assert_response :success
    assert_select "a[href=?]", card_path(foreign), 0
    assert_not_includes response.body, "Carte catalane"
  end

  # ---- Calendrier du projet ------------------------------------------------

  test "le flux iCal « Événements + tâches » embarque les cartes datées ouvertes, pas les closes" do
    seed_card("Livraison du grillage", due_on: Date.current)
    seed_card("Déjà faite", due_on: Date.current, column: @done)
    seed_card("Sans échéance")
    schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording

    # Le flux s'authentifie par un jeton signé (il est consommé par un client iCal
    # externe, hors session) — on en fabrique un, comme la vue le fait.
    token = @user.signed_id(purpose: :calendar_feed)
    get ical_schedule_path(schedule, token: token, show: "events_tasks")
    assert_response :success

    body = response.body
    assert_includes body, "Livraison du grillage", "une carte datée et ouverte entre dans le flux"
    assert_not_includes body, "Déjà faite", "une carte en colonne Terminé est close"
    assert_not_includes body, "Sans échéance", "sans date, rien à poser dans un calendrier"
    # L'UID nomme le vrai type plutôt que d'appeler « todo » une carte.
    card = Recording.where(recordable_type: "Card").find_by(title: "Livraison du grillage")
    assert_includes body, "UID:terranova-card-#{card.id}@"
  end
end
