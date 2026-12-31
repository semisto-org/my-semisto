require "test_helper"

# #601 — to-dos récurrentes : la série (🔄) porte le planning, chaque occurrence
# (🗓️) est une tâche ordinaire née à sa date.
#
# La règle de Basecamp (article 1077) qu'il faut prouver, et qui n'est PAS celle
# de Todoist : les occurrences naissent au fil du CALENDRIER, pas à
# l'achèvement. C'est ce qui fait qu'une occurrence oubliée devient en retard
# quand la suivante arrive, au lieu de s'évaporer parce que personne ne l'a
# cochée. Un test ment vite ici : il suffirait de cocher pour voir une nouvelle
# occurrence et de croire le moteur bon.
class TodoRecurrenceTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    [ @user, @other_one ].each { |u| @project.project_memberships.create!(user: u) }
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                                recordable: Todolist.new, title: "Sprint")
    @monday = Date.new(2026, 8, 3) # un lundi
  end

  def compose_series(recurrence: "weekly", due_on: nil, until_date: nil, title: "Arroser la serre")
    rec = Recording.compose!(
      bucket: @project, creator: @user, parent: @selected_list,
      recordable: Todo.new(due_on: due_on || @monday, recurrence: recurrence,
                           recurrence_role: "series", recurrence_until: until_date),
      title: title
    )
    rec
  end

  def instances_of(series_recording)
    TodoSeries.new(series_recording.recordable).instances
  end

  # ── Le calendrier des règles ───────────────────────────────────────────────

  test "chaque règle simple donne la date suivante attendue" do
    monday = Date.new(2026, 8, 3)
    friday = Date.new(2026, 8, 7)

    following = ->(rule, from, anchor: monday, config: {}) do
      RecurrenceSchedule.new(rule: rule, anchor: anchor, config: config).next_after(from)
    end

    assert_equal monday + 1, following.("daily", monday)
    # weekday saute le week-end : après vendredi, c'est lundi.
    assert_equal Date.new(2026, 8, 10), following.("weekday", friday)
    assert_equal monday + 7, following.("weekly", monday)
    assert_equal monday + 14, following.("biweekly", monday)
    assert_equal Date.new(2026, 9, 3), following.("monthly", monday)
    assert_equal Date.new(2026, 9, 3), following.("monthly_by_weekday", monday)
    assert_equal Date.new(2027, 8, 3), following.("yearly", monday)
    # weekly_custom : mercredi et vendredi, une semaine sur deux.
    assert_equal Date.new(2026, 8, 5),
      following.("weekly_custom", monday, config: { "interval" => 2, "weekdays" => %w[WE FR] })
    assert_equal Date.new(2026, 10, 15),
      following.("monthly_custom", Date.new(2026, 8, 15), anchor: Date.new(2026, 8, 15),
                config: { "interval" => 2, "monthday" => 15 })
    assert_nil following.("none", monday), "une tâche ponctuelle n'a pas de date suivante"
  end

  test "la borne de fin de série est inclusive et arrête le calendrier" do
    schedule = RecurrenceSchedule.new(rule: "weekly", anchor: @monday)
    assert_equal @monday + 7, schedule.next_after(@monday, until_date: @monday + 7), "la borne elle-même est atteignable"
    assert_nil schedule.next_after(@monday, until_date: @monday + 6), "au-delà de la borne, plus rien"
  end

  # ── Création ───────────────────────────────────────────────────────────────

  test "créer avec une échéance ET une règle donne la série ET sa première occurrence" do
    assert_difference -> { Todo.count }, 2 do
      post todolist_todos_path(@selected_list), params: {
        todo: { title: "Arroser la serre", due_on: @monday.to_s, recurrence: "weekly",
                assignee_ids: [ "", @other_one.id.to_s ] }
      }
    end
    series = Recording.where(recordable_type: "Todo").order(:created_at).first
    assert series.recordable.series?
    assert_equal "weekly", series.recordable.recurrence

    occurrences = instances_of(series)
    assert_equal 1, occurrences.size
    occ = occurrences.first.recordable
    assert occ.instance?
    assert_equal @monday, occ.due_on
    assert_equal series.parent, occurrences.first.parent, "l'occurrence vit dans la MÊME liste"
    assert_equal [ @other_one.id ], occ.assignee_ids, "l'occurrence hérite des assignés à sa naissance"
  end

  test "sans règle, rien ne change : une seule tâche, standalone" do
    assert_difference -> { Todo.count }, 1 do
      post todolist_todos_path(@selected_list), params: { todo: { title: "Tâche simple", due_on: @monday.to_s } }
    end
    assert Recording.where(recordable_type: "Todo").order(:created_at).last.recordable.standalone?
  end

  test "une règle sans échéance ne crée pas de série : il n'y a pas d'ancre" do
    assert_difference -> { Todo.count }, 1 do
      post todolist_todos_path(@selected_list), params: { todo: { title: "Sans date", recurrence: "weekly" } }
    end
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last.recordable
    assert todo.standalone?
    assert_equal "none", todo.recurrence
  end

  # ── Le job ─────────────────────────────────────────────────────────────────

  test "le job crée l'occurrence suivante quand la précédente est échue, et une seule" do
    series = compose_series
    TodoSeries.new(series.recordable).advance!(today: @monday)
    assert_equal 1, instances_of(series).size

    # Toujours le même jour : rien de neuf, l'occurrence courante n'est pas échue.
    assert_no_difference -> { Todo.count } do
      TodoRecurrenceJob.perform_now(on: @monday)
    end

    # Le lendemain de l'échéance : la suivante naît, à la bonne date.
    assert_difference -> { Todo.count }, 1 do
      TodoRecurrenceJob.perform_now(on: @monday + 1)
    end
    assert_equal [ @monday, @monday + 7 ], instances_of(series).map { |r| r.recordable.due_on }

    # Idempotence : relancé le même jour, il ne double rien.
    assert_no_difference -> { Todo.count } do
      TodoRecurrenceJob.perform_now(on: @monday + 1)
    end
  end

  test "une série bornée s'arrête à sa date de fin" do
    series = compose_series(until_date: @monday + 3)
    TodoSeries.new(series.recordable).advance!(today: @monday)

    assert_no_difference -> { Todo.count } do
      TodoRecurrenceJob.perform_now(on: @monday + 1)
    end
    assert_equal 1, instances_of(series).size
  end

  test "une série à la corbeille cesse de battre" do
    series = compose_series
    TodoSeries.new(series.recordable).advance!(today: @monday)
    series.trash!

    assert_no_difference -> { Todo.count } do
      TodoRecurrenceJob.perform_now(on: @monday + 1)
    end
  end

  # ── Complétion ─────────────────────────────────────────────────────────────

  test "cocher une occurrence ne touche QUE l'occurrence — aucune ne naît" do
    series = compose_series
    TodoSeries.new(series.recordable).advance!(today: @monday)
    occ = instances_of(series).first

    assert_no_difference -> { Todo.count } do
      patch todo_path(occ)
    end
    assert occ.recordable.reload.completed?
    assert_not series.recordable.reload.completed?, "la série ne se coche pas — c'est le planning"
    assert_equal 1, instances_of(series).size
  end

  # ── Édition de la série ────────────────────────────────────────────────────

  test "changer la règle remplace les occurrences futures et laisse les accomplies" do
    series = compose_series
    TodoSeries.new(series.recordable).advance!(today: @monday)
    past = instances_of(series).first
    past.recordable.complete!(by: @user)

    # Une occurrence FUTURE, née par le job une fois la première échue.
    TodoRecurrenceJob.perform_now(on: @monday + 1)
    future = instances_of(series).last
    assert_equal @monday + 7, future.recordable.due_on

    travel_to @monday + 1 do
      patch todo_path(series), params: { todo: { recurrence: "daily" } }
    end

    assert_equal "trashed", future.reload.status, "l'occurrence future est remplacée"
    assert_equal "active", past.reload.status, "l'accomplie est intacte"
    assert_equal "daily", series.recordable.reload.recurrence
  end

  test "règle remise à none : les futures partent, la série redevient une tâche ordinaire" do
    series = compose_series
    TodoSeries.new(series.recordable).advance!(today: @monday)
    future = instances_of(series).first

    travel_to @monday - 1 do
      patch todo_path(series), params: { todo: { recurrence: "none" } }
    end

    assert_equal "trashed", future.reload.status
    assert series.recordable.reload.standalone?
    assert_equal "none", series.recordable.recurrence
  end

  test "mettre la série à la corbeille emmène ses occurrences futures, pas les accomplies" do
    series = compose_series
    TodoSeries.new(series.recordable).advance!(today: @monday)
    done = instances_of(series).first
    done.recordable.complete!(by: @user)
    TodoRecurrenceJob.perform_now(on: @monday + 1)
    future = instances_of(series).last

    travel_to @monday + 1 do
      series.trash!
    end

    assert_equal "trashed", future.reload.status
    assert_equal "active", done.reload.status
  end

  # ── Effet émergent : le rappel J-1 marche sans code spécial ─────────────────

  test "le rappel d'échéance J-1 rappelle une occurrence comme n'importe quelle tâche" do
    series = compose_series(due_on: Date.current + 1)
    TodoSeries.new(series.recordable).advance!
    occ = instances_of(series).first
    occ.recordable.assignee_ids = [ @other_one.id ]
    @other_one.update!(deadline_reminders: true)

    assert_difference -> { Notification.where(recipient: @other_one, kind: "reminder").count }, 1 do
      DeadlineReminderJob.perform_now
    end
    assert_equal occ, Notification.where(recipient: @other_one, kind: "reminder").last.recording
  end

  # ── Les écrans ─────────────────────────────────────────────────────────────

  test "la rangée « Répéter » est masquée sans échéance et révélée avec" do
    get todoset_path(@set, nouvelle_tache: @selected_list.id, ancienne: 1)
    row = css_select("[data-testid=todo-add-repeat-row]").first
    assert row, "la rangée existe au formulaire de création"
    assert row.attributes.key?("hidden"), "sans échéance, elle est masquée — comme chez eux"

    # Une tâche datée en édition : la rangée est offerte d'emblée.
    dated = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                               recordable: Todo.new(due_on: @monday), title: "Datée")
    get todoset_path(@set, edition: dated.id, ancienne: 1)
    row = css_select("[data-testid=todo-edit-repeat-row]").first
    assert_not row.attributes.key?("hidden"), "avec une échéance, la rangée est visible"
  end

  test "la série porte l'insigne ↻ et PAS de case à cocher ; l'occurrence porte son renvoi" do
    series = compose_series
    TodoSeries.new(series.recordable).advance!(today: @monday)

    get todoset_path(@set, ancienne: 1)
    assert_equal 1, css_select("[data-testid=todo-series-badge]").size
    assert_equal 1, css_select("[data-testid=todo-instance-badge]").size
    # La case de la série n'existe pas : son formulaire de bascule non plus.
    assert_empty css_select("form[action='#{todo_path(series)}'] button")
  end

  test "la page de la série montre sa règle et ses occurrences ; l'occurrence renvoie à la série" do
    series = compose_series
    TodoSeries.new(series.recordable).advance!(today: @monday)
    occ = instances_of(series).first

    get todo_path(series, ancienne: 1)
    assert_response :success
    assert_equal 1, css_select("[data-testid=todo-repeat-row]").size
    assert_equal 1, css_select("[data-testid=todo-series-instances]").size
    assert_equal 1, css_select("[data-testid=todo-series-header]").size
    assert_not_includes response.body, I18n.t("ui.marquer_accomplie"),
      "la page de la série ne doit pas offrir de la cocher — la liste ne l'offre pas non plus"

    get todo_path(occ, ancienne: 1)
    assert_response :success
    assert_equal 1, css_select("[data-testid=todo-instance-series-link]").size
    assert_empty css_select("[data-testid=todo-repeat-row]"),
      "une occurrence ne porte pas de règle : le planning appartient à la série"
  end

  # ── La spine API ───────────────────────────────────────────────────────────

  test "l'API pose une série, la sérialise et l'arrête" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    assert_difference -> { Todo.count }, 2 do
      post "/api/v1/recordings", headers: auth, params: {
        type: "Todo", project_id: @project.id, parent_id: @selected_list.id, title: "Par la spine",
        due_on: @monday.to_s, recurrence: "weekly", recurrence_until: (@monday + 30).to_s
      }
    end
    assert_response :created
    id = JSON.parse(response.body).dig("recording", "id")
    series = Recording.find(id)
    assert series.recordable.series?

    get "/api/v1/recordings/#{id}", headers: auth
    block = JSON.parse(response.body).dig("recording", "todo")
    assert_equal "weekly", block["recurrence"]
    assert_equal "series", block["recurrence_role"]
    assert_equal (@monday + 30).to_s, block["recurrence_until"]

    # L'occurrence porte l'id du RECORDING de sa série, pas celui du Todo.
    occ = instances_of(series).first
    get "/api/v1/recordings/#{occ.id}", headers: auth
    assert_equal series.id, JSON.parse(response.body).dig("recording", "todo", "series_id")

    travel_to @monday - 1 do
      patch "/api/v1/recordings/#{id}", headers: auth, params: { recurrence: "none" }
    end
    assert_response :success
    assert series.recordable.reload.standalone?
    assert_equal "trashed", occ.reload.status
  end
end
