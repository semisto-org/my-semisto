require "test_helper"

# ISC-39 (art. 1161) — les rapports « travail » : Upcoming assignments, Overdue
# to-dos, Unassigned work, Someone's assignments.
#
# Deux invariants tenus par tous : ils agrègent **to-dos ET cartes** (Basecamp
# traite les deux comme du travail), et ils honorent l'appartenance aux projets
# (§10.2) — un rapport ne montre jamais un projet auquel on n'a pas accès.
class ReportsWorkTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    # Rôle posé EXPLICITEMENT : un admin de hub voit tous les projets (c'est
    # voulu), ce qui rendrait le test d'isolation par projet vide de sens.
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")
    @other = users(:two)
    @other.update!(full_name: "Marie Dupont")
    Membership.find_or_create_by!(user: @other, hub: @hub).update_column(:role, "member")

    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "all_access")
    @todoset = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset, recordable: Todolist.new, title: "Plantation")

    sign_in_as @user
    post switch_hub_path(@hub)
  end

  def todo(title:, due_on: nil, assignees: [], completed: false)
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                             recordable: Todo.new(due_on: due_on, completed: completed), title: title)
    assignees.each { |u| rec.recordable.todo_assignments.create!(user: u) }
    rec
  end

  test "upcoming lists work due in the next two weeks, not beyond" do
    todo(title: "Commander les plants", due_on: Date.current + 3)
    todo(title: "Bien plus tard", due_on: Date.current + 60)

    get upcoming_report_path

    assert_response :success
    assert_match "Commander les plants", response.body
    assert_no_match "Bien plus tard", response.body
  end

  test "upcoming ignores work that is already overdue" do
    todo(title: "Déjà en retard", due_on: Date.current - 2)

    get upcoming_report_path

    assert_no_match "Déjà en retard", response.body
  end

  test "overdue groups by how overdue the work is" do
    todo(title: "Hier", due_on: Date.current - 1)
    todo(title: "Semaine passée", due_on: Date.current - 5)
    todo(title: "Il y a longtemps", due_on: Date.current - 40)

    get overdue_report_path

    assert_response :success
    assert_select "[data-testid=overdue-bucket-today]"
    assert_select "[data-testid=overdue-bucket-this_week]"
    assert_select "[data-testid=overdue-bucket-older]"
    assert_match "Hier", response.body
    assert_match "Il y a longtemps", response.body
  end

  test "a completed to-do is never overdue" do
    todo(title: "Faite et datée", due_on: Date.current - 10, completed: true)

    get overdue_report_path

    assert_no_match "Faite et datée", response.body
    assert_select "[data-testid=report-empty]"
  end

  test "unassigned lists only work nobody has taken" do
    todo(title: "Personne dessus")
    todo(title: "Prise par Marie", assignees: [ @other ])

    get unassigned_report_path

    assert_response :success
    assert_match "Personne dessus", response.body
    assert_no_match "Prise par Marie", response.body
  end

  test "someone's assignments shows that person's work across projects" do
    todo(title: "Pour Marie", assignees: [ @other ])
    todo(title: "Pour moi", assignees: [ @user ])

    get person_assignments_report_path(person_id: @other.id)

    assert_response :success
    assert_match "Pour Marie", response.body
    assert_no_match "Pour moi", response.body
  end

  test "someone's assignments defaults to the signed-in user" do
    todo(title: "Pour moi", assignees: [ @user ])

    get person_assignments_report_path

    assert_response :success
    assert_match "Pour moi", response.body
  end

  # §10.2 — la visibilité par projet est le garde-fou de tous les rapports.
  test "reports never surface work from a project the user cannot see" do
    private_project = Project.create!(hub: @hub, name: "Secret", kind: "circle", creator: @other, access: "invite_only")
    private_project.project_memberships.find_or_create_by!(user: @other)
    # #1170 — le décor est écrit par son membre ; la personne connectée n'en est
    # pas membre, et c'est ce que le rapport doit continuer d'ignorer.
    ecrire_en_tant_que(@other) do
      set = private_project.install_tool!(kind: "todoset", name: "To-dos", creator: @other).root_recording
      list = Recording.compose!(bucket: private_project, creator: @other, parent: set, recordable: Todolist.new, title: "Privé")
      Recording.compose!(bucket: private_project, creator: @other, parent: list,
                         recordable: Todo.new(due_on: Date.current - 1), title: "Tâche confidentielle")
    end

    get overdue_report_path
    assert_no_match "Tâche confidentielle", response.body

    get unassigned_report_path
    assert_no_match "Tâche confidentielle", response.body
  end

  test "every report screen links to the others" do
    [ reports_path, upcoming_report_path, overdue_report_path, unassigned_report_path, person_assignments_report_path ].each do |path|
      get path
      assert_response :success
      assert_select "[data-testid=reports-nav] a[href=?]", overdue_report_path
    end
  end

  # ISC-39 (art. 1161 #8) — activité d'une personne.
  test "someone's activity lists only that person's events" do
    # Les Events naissent des actions de contrôleur (`record_event!`), pas d'un
    # `Recording.compose!` direct — le rapport lit le journal, pas les objets.
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    post message_board_messages_path(board), params: { message: { title: "Réunion verger", body: "<div>RDV</div>" } }

    get person_activity_report_path(person_id: @user.id)

    assert_response :success
    assert_select "[data-testid=activity-item]"
  end

  test "someone's activity never leaks a project the user cannot see" do
    hidden = Project.create!(hub: @hub, name: "Secret activité", kind: "circle", creator: @other, access: "invite_only")
    hidden.project_memberships.find_or_create_by!(user: @other)
    ecrire_en_tant_que(@other) { hidden.install_tool!(kind: "message_board", name: "Annonces", creator: @other) }

    get person_activity_report_path(person_id: @other.id)

    assert_response :success
    assert_no_match "Secret activité", response.body
  end

  # ISC-39 (art. 1161 #7) — ajoutées / terminées.
  test "throughput counts work added and completed over the window" do
    todo(title: "Ajoutée aujourd'hui")
    done = todo(title: "Terminée aujourd'hui")
    done.recordable.update!(completed: true, completed_at: Time.current)

    get throughput_report_path(days: 7)

    assert_response :success
    assert_select "[data-testid=added-total]", text: "2"
    assert_select "[data-testid=completed-total]", text: "1"
    assert_select "[data-testid=throughput-chart]"
  end

  test "throughput filters by kind" do
    todo(title: "Une to-do")

    get throughput_report_path(days: 7, kind: "card")

    assert_response :success
    assert_select "[data-testid=added-total]", text: "0"
  end

  # La fenêtre couvre chaque jour, même vide : un trou se lirait comme une absence
  # de données plutôt que comme une absence d'activité.
  test "throughput renders one bar per day of the window" do
    get throughput_report_path(days: 7)

    assert_select "[data-testid=throughput-chart] > div", count: 7
  end

  # ISC-39 (art. 1161 #10) + ISC-39b — feuilles de temps par personne × projet ×
  # période, facturable / bénévole distinguées.
  test "timesheets split billable from volunteer hours" do
    tool = @project.install_tool!(kind: "reporting", name: "Reporting", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: tool,
                       recordable: Timesheet.new(user: @user, hours: 3, worked_on: Date.current, billable: true), title: "Design")
    Recording.compose!(bucket: @project, creator: @user, parent: tool,
                       recordable: Timesheet.new(user: @user, hours: 2, worked_on: Date.current, billable: false), title: "Bénévolat")

    get timesheets_report_path

    assert_response :success
    assert_select "[data-testid=total-hours]", text: /5/
    assert_select "[data-testid=billable-hours]", text: /3/
    assert_select "[data-testid=volunteer-hours]", text: /2/
    assert_select "[data-testid=timesheets-by-person] [data-testid=timesheet-row]", count: 1
  end

  # ISC-1239 (#1242) — TROIS totaux, et le hors-forfait en colonne à part : par
  # personne ET par projet, parce que savoir QUELS projets dépassent leur
  # forfait est la moitié de l'intérêt du chiffre. Le jeu est celui de l'issue —
  # 2 h dans le forfait, 1 h hors forfait, 1 h Semos.
  test "timesheets report splits within-package, beyond-package and Semos hours" do
    tool = @project.install_tool!(kind: "reporting", name: "Reporting", creator: @user).root_recording
    [ [ 2, true, false, "Forfait" ], [ 1, true, true, "Dépassement" ], [ 1, false, false, "Semos" ] ].each do |h, b, au_dela, titre|
      Recording.compose!(bucket: @project, creator: @user, parent: tool,
                         recordable: Timesheet.new(user: @user, hours: h, worked_on: Date.current,
                                                   billable: b, beyond_package: au_dela), title: titre)
    end

    get timesheets_report_path
    assert_response :success

    assert_select "[data-testid=total-hours]", text: /4/
    assert_select "[data-testid=billable-hours]", text: /2/
    assert_select "[data-testid=beyond-package-hours]", text: /1/
    assert_select "[data-testid=volunteer-hours]", text: /1/

    # La ligne par projet porte la même coupe.
    assert_select "[data-testid=timesheets-by-project] [data-testid=row-beyond-package]", text: /1/
    assert_select "[data-testid=timesheets-by-project] [data-testid=row-within-package]", text: /2/
    # Et le bloc ratio, lui, garde sa définition : 3 h facturables sur 4.
    assert_select "[data-testid=ratio-share]", text: I18n.t("ui.ratio_part_facturee", percent: 75)
  end

  test "timesheets exclude entries outside the date range" do
    tool = @project.install_tool!(kind: "reporting", name: "Reporting", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: tool,
                       recordable: Timesheet.new(user: @user, hours: 4, worked_on: Date.current - 200), title: "Vieux")

    get timesheets_report_path

    assert_select "[data-testid=total-hours]", text: /0/
  end

  # ISC-39 (art. 1161 #1) — la frise dérive son étendue de ce qui est daté.
  test "the lineup draws a bar for a project with dated work" do
    todo(title: "Jalon planté", due_on: Date.current + 3)

    get lineup_report_path

    assert_response :success
    assert_select "[data-testid=lineup-row]"
    assert_select "[data-testid=lineup-milestone]"
    assert_match "Verger nord", response.body
  end

  test "a project with nothing dated gets no bar" do
    todo(title: "Sans échéance")

    get lineup_report_path

    assert_select "[data-testid=report-empty]"
  end

  test "the lineup navigates back and forward" do
    get lineup_report_path

    assert_select "[data-testid=lineup-prev]"
    assert_select "[data-testid=lineup-next]"
    assert_select "[data-testid=lineup-today]"
  end

  # Une date invalide dans l'URL ne doit pas casser l'écran.
  test "an unparseable date falls back to today" do
    get lineup_report_path(on: "pas-une-date")

    assert_response :success
  end
end
