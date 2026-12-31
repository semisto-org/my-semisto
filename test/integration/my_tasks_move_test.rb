require "test_helper"

# 2026-10-28 — Mohammad, relayé par Michael : « pouvoir déplacer une tâche dans
# une autre liste / un autre projet facilement depuis cette modale […] aussi avec
# les nouveaux "rappels", qu'il pourrait utiliser un peu comme une inbox avant
# tri ». `TaskMove`.
class MyTasksMoveTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @orchard = project!("Verger nord")
    @verger_set = @orchard.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @seedling = list!(@orchard, @verger_set, "Semis")
    @planting = list!(@orchard, @verger_set, "Plantation")
    @group = Recording.compose!(bucket: @orchard, creator: @user, parent: @planting,
                                 recordable: TodoGroup.new, title: "Haies")

    @nursery = project!("Pépinière")
    @pep_set = @nursery.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @rempotage = list!(@nursery, @pep_set, "Rempotage")

    @task = TodoComposer.add!(@seedling, creator: @user,
                                       attrs: { title: "Commander les graines", assignee_ids: [ @user.id ] })
  end

  teardown { Current.user = nil }

  def project!(name)
    p = Project.create!(hub: @hub, name: name, kind: "circle", creator: @user, access: "invite_only")
    p.project_memberships.create!(user: @user)
    p
  end

  def list!(project, set, title)
    Recording.compose!(bucket: project, creator: @user, parent: set, recordable: Todolist.new, title: title)
  end

  # ── L'ouverture du geste ──────────────────────────────────────────────────

  test "la ligne d'une tâche porte « Déplacer », et le menu ne se calcule qu'à l'ouverture" do
    get my_tasks_popup_path
    assert_response :success
    assert_select "[data-testid=my-task] [data-testid=task-move-open][href=?]",
                  my_tasks_popup_path(move: "todo-#{@task.id}")
    assert_select "[data-testid=task-move]", count: 0

    get my_tasks_popup_path(move: "todo-#{@task.id}")
    assert_select "form[data-testid=task-move-form][action=?][data-turbo-frame=?]",
                  move_my_task_path(@task), "my-tasks-popup-content"
    assert_select "[data-testid=task-move-destination] optgroup[label=?]", "Verger nord" do
      assert_select "option", text: "Tâches libres"
      assert_select "option", text: "Plantation"
      assert_select "option", text: "Plantation › Haies"
      # On ne « déplace » pas là où l'on est déjà.
      assert_select "option", text: "Semis", count: 0
    end
    assert_select "[data-testid=task-move-destination] optgroup[label=?] option", "Pépinière", text: "Rempotage"
  end

  # 2026-10-30 (Michael) — « il nous faut un dropdown dynamique avec recherche ».
  test "le menu « Déplacer » se cherche, groupé par projet, déjà ouvert" do
    get my_tasks_popup_path(move: "todo-#{@task.id}")
    assert_select "[data-testid=task-move-picker][data-controller~=select-search]" \
                  "[data-select-search-group-search-value=true][data-select-search-open-on-connect-value=true]" do
      assert_select "select[data-select-search-target=select] option[data-placeholder][value='']", text: "Choisir une liste…"
      assert_select "input[data-testid=task-move-search][placeholder=?]", "Chercher un projet ou une liste…"
    end
    assert_select "[data-testid=task-move][data-frame-scroll-reveal]"
  end

  # 2026-10-30 (Michael) — « je veux pouvoir accéder à un projet / une liste ».
  test "le projet et la liste d'un groupe mènent à leur page, hors de la popup" do
    get my_tasks_popup_path
    assert_select "a[data-testid=my-tasks-project-name][href=?][data-turbo-frame=_top]", project_path(@orchard), text: "Verger nord"
    assert_select "a[data-testid=my-tasks-sublist-link][href=?][data-turbo-frame=_top]", todolist_path(@seedling), text: "Semis"
  end

  # 2026-10-30 (Michael) — une infobulle sur chacune des trois icônes, et le
  # dépli des terminées dit qu'il AJOUTE (il ne remplace pas la liste).
  test "les trois icônes portent leur infobulle, et le dépli dit « Afficher aussi »" do
    get my_tasks_popup_path
    assert_select "[data-testid=my-task]" do
      assert_select "button.tn-tip[data-testid=up-next-add][data-tip=?]", "Mettre dans les tâches prioritaires"
      assert_select "a.tn-tip[data-testid=task-move-open][data-tip=?]", "Déplacer vers une autre liste ou un autre projet"
      assert_select "button.tn-tip[data-testid=my-task-archive][data-tip=?]", "Archiver cette tâche"
    end
    assert_select "[data-testid=my-tasks-popup][data-controller~=frame-scroll]"
    assert_select "[data-testid=my-tasks-show-completed]", text: "Afficher aussi mes tâches terminées"
  end

  test "un projet design ou un projet dont je ne suis pas membre n'est pas offert" do
    design = project!("Jardin Dupont")
    design.update_columns(kind: "design")
    design.install_tool!(kind: "todoset", name: "À faire", creator: @user)
    closed = Project.create!(hub: @hub, name: "Projet fermé", kind: "circle", creator: @other_one, access: "invite_only")
    closed.install_tool!(kind: "todoset", name: "À faire", creator: @other_one)

    get my_tasks_popup_path(move: "todo-#{@task.id}")
    assert_select "[data-testid=task-move-destination] optgroup[label=?]", "Jardin Dupont", count: 0
    assert_select "[data-testid=task-move-destination] optgroup[label=?]", "Projet fermé", count: 0
  end

  # ── Une to-do ─────────────────────────────────────────────────────────────

  test "déplacer une tâche vers une liste d'un autre projet, depuis la popup" do
    patch move_my_task_path(@task), params: { destination: "list:#{@rempotage.id}", popup: "1", q: "graines" }
    assert_redirected_to my_tasks_popup_path(q: "graines")

    @task.reload
    assert_equal @rempotage, @task.parent
    assert_equal @nursery, @task.bucket
    assert_equal [ @user.id ], @task.recordable.assignee_ids

    follow_redirect!
    assert_select "[data-testid=task-moved]", text: /Tâche déplacée vers « Pépinière › Rempotage »/
    assert_select "[data-testid=task-moved-link][href=?]", todo_path(@task)
  end

  test "déplacer vers un groupe, ou vers les tâches libres d'un projet (créées à la demande)" do
    patch move_my_task_path(@task), params: { destination: "list:#{@group.id}" }
    assert_redirected_to my_tasks_path
    assert_equal @group, @task.reload.parent

    assert_nil @pep_set.loose_todolist
    patch move_my_task_path(@task), params: { destination: "project:#{@nursery.id}" }
    assert @task.reload.parent.recordable.loose?
    assert_equal @nursery, @task.bucket
    # Le geste de la page pleine revient sur `my_tasks_path` : la page v1, lue en `?ancienne=1` (sans elle, l'écran React).
    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=task-moved]", text: /Pépinière › Tâches libres/
  end

  test "une destination forgée (autre projet, liste inconnue) est refusée sans rien bouger" do
    closed = Project.create!(hub: @hub, name: "Projet fermé", kind: "circle", creator: @other_one, access: "invite_only")
    set = closed.install_tool!(kind: "todoset", name: "À faire", creator: @other_one).root_recording
    hidden = Recording.compose!(bucket: closed, creator: @other_one, parent: set, recordable: Todolist.new, title: "Secrète")

    [ "list:#{hidden.id}", "project:#{closed.id}", "list:0", "n'importe quoi" ].each do |dest|
      patch move_my_task_path(@task), params: { destination: dest, popup: "1" }
      assert_redirected_to my_tasks_popup_path
      follow_redirect!
      assert_select "[data-testid=task-moved]", text: /pas possible/
      assert_equal @seedling, @task.reload.parent, dest
    end
  end

  test "une carte n'a pas de bouton « Déplacer » (elle vit dans une colonne)" do
    assert TaskMove.movable?(@task)
    under = Recording.compose!(bucket: @orchard, creator: @user, parent: @task, recordable: Todo.new, title: "Sous")
    assert_not TaskMove.movable?(under)
  end

  # ── Un rappel ─────────────────────────────────────────────────────────────

  test "ranger un rappel : il devient une tâche assignée à soi, avec son échéance, et quitte « Mes rappels »" do
    reminder = PersonalReminder.create!(user: @user, hub: @hub, title: "Appeler le pépiniériste", due_on: Date.new(2026, 11, 3))

    get my_tasks_popup_path
    assert_select "[data-testid=my-reminder] [data-testid=task-move-open][href=?]",
                  my_tasks_popup_path(move: "reminder-#{reminder.id}")
    get my_tasks_popup_path(move: "reminder-#{reminder.id}")
    assert_select "form[data-testid=task-move-form][action=?]", move_personal_reminder_path(reminder)
    assert_select "[data-testid=task-move]", text: /Il devient une tâche du projet choisi/

    assert_difference -> { Todo.count } => 1, -> { PersonalReminder.count } => -1 do
      patch move_personal_reminder_path(reminder), params: { destination: "list:#{@seedling.id}", popup: "1" }
    end
    assert_redirected_to my_tasks_popup_path

    todo = Recording.where(recordable_type: "Todo").order(:id).last
    assert_equal [ "Appeler le pépiniériste", @seedling, [ @user.id ], Date.new(2026, 11, 3) ],
                 [ todo.title, todo.parent, todo.recordable.assignee_ids, todo.recordable.due_on ]

    follow_redirect!
    assert_select "[data-testid=task-moved]", text: /Rappel rangé dans « Verger nord › Semis »/
    assert_select "[data-testid=my-reminder]", count: 0
    assert_select "[data-testid=my-task] a", text: "Appeler le pépiniériste"
  end

  test "le rappel d'un autre répond 404, et un refus garde le rappel" do
    other = PersonalReminder.create!(user: @other_one, hub: @hub, title: "Le sien")
    patch move_personal_reminder_path(other), params: { destination: "list:#{@seedling.id}" }
    assert_response :not_found

    mine = PersonalReminder.create!(user: @user, hub: @hub, title: "Le mien")
    assert_no_difference -> { Todo.count } do
      patch move_personal_reminder_path(mine), params: { destination: "list:0" }
    end
    assert PersonalReminder.exists?(mine.id)
  end

  test "un rappel terminé n'a pas de bouton « Déplacer »" do
    PersonalReminder.create!(user: @user, hub: @hub, title: "Fait", completed_at: Time.current)
    get my_tasks_popup_path(completed: "1")
    assert_select "[data-testid=my-reminder-completed]"
    assert_select "[data-testid=my-reminder-completed] [data-testid=task-move-open]", count: 0
  end

  # ── L'API ─────────────────────────────────────────────────────────────────

  test "API : ranger un rappel par jeton" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "cli-ranger")
    auth = { "Authorization" => "Bearer #{token.raw_token}" }
    reminder = PersonalReminder.create!(user: @user, hub: @hub, title: "Trier les étiquettes")

    post "/api/v1/my/reminders/#{reminder.id}/move", params: { destination: "project:#{@orchard.id}" }, headers: auth, as: :json
    assert_response :created
    assert_not PersonalReminder.exists?(reminder.id)
    todo = Recording.where(recordable_type: "Todo").order(:id).last
    assert todo.parent.recordable.loose?

    # 2026-12-16 — les détails du rappel deviennent les notes de la tâche.
    detailed = PersonalReminder.create!(user: @user, hub: @hub, title: "Avec détails", notes: "<p>Les étiquettes <em>bleues</em></p>")
    post "/api/v1/my/reminders/#{detailed.id}/move", params: { destination: "project:#{@orchard.id}" }, headers: auth, as: :json
    assert_response :created
    notes = Recording.where(recordable_type: "Todo").order(:id).last.recordable.notes
    assert_includes notes.to_s, "<em>bleues</em>"

    other = PersonalReminder.create!(user: @user, hub: @hub, title: "Encore")
    post "/api/v1/my/reminders/#{other.id}/move", params: { destination: "list:0" }, headers: auth, as: :json
    assert_response :unprocessable_content
    assert_equal "invalid_destination", JSON.parse(response.body).dig("error", "code")
  end
end
