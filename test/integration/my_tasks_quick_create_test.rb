require "test_helper"

# 2026-10-27 (Michael) — « Le popup "Mes tâches" est très pratique. Mais ce serait
# encore plus pratique de pouvoir y créer une tâche rapidement : qu'on lie à un
# projet, ou qu'on envoie vers une réunion prochaine, ou qu'on veut juste comme
# reminder. »
class MyTasksQuickCreateTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "invite_only")
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other_one)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @other_one).root_recording
    @type = @hub.meeting_types.create!(name: "Cercle Pépinière")
  end

  teardown { Current.user = nil }

  def meeting!(title, at_time, organisateur:, participants: [])
    entry = Recording.compose!(bucket: @project, creator: @other_one, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: at_time, ends_at: at_time + 2.hours, meeting_type: @type),
      title: title).recordable
    entry.designate_organizers!([ organisateur.id ])
    entry.designate_participants!(participants.map(&:id)) if participants.any?
    entry
  end

  def create(fields = {}, popup: true, **remainder)
    fields = fields.merge(remainder)
    post create_my_task_path(popup: (popup ? "1" : nil)), params: { quick_task: fields }
  end

  # ── Le formulaire ──────────────────────────────────────────────────────────

  test "la popup porte le bouton « Nouvelle tâche » et le formulaire aux trois destinations" do
    get my_tasks_popup_path
    assert_response :success
    assert_select "[data-testid=quick-task-open]", text: /Nouvelle tâche/
    assert_select "form[data-testid=quick-task-form][data-turbo-frame=?]", "my-tasks-popup-content"
    %w[project meeting reminder].each do |key|
      assert_select "[data-testid=quick-task-destination-#{key}]"
    end
    assert_select "[data-testid=quick-task-project-select] option", text: "Verger nord"
  end

  test "l'onglet « Ce que j'ai confié » n'a pas de bouton de création" do
    get my_tasks_popup_path(tab: "assigned")
    assert_select "[data-testid=quick-task-open]", count: 0
  end

  test "un projet design n'est pas proposé (pas de To-dos, #1681)" do
    design = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    design.project_memberships.create!(user: @user)
    design.install_tool!(kind: "todoset", name: "À faire", creator: @user)
    get my_tasks_popup_path
    assert_select "[data-testid=quick-task-project-select] option", text: "Jardin Dupont", count: 0
  end

  # ── 1. Dans un projet ──────────────────────────────────────────────────────

  test "une tâche liée à un projet naît dans ses Tâches libres, assignée à soi, et apparaît dans Mes tâches" do
    assert_difference -> { Todo.count }, 1 do
      create(title: "Commander les tuteurs", destination: "project", project_id: @project.id, due_on: "2026-11-05")
    end
    assert_redirected_to my_tasks_popup_path(quick_destination: "project", quick_project_id: @project.id)

    rec = Recording.where(recordable_type: "Todo").order(:id).last
    assert_equal "Commander les tuteurs", rec.title
    assert_equal @project, rec.bucket
    assert rec.parent.recordable.loose?, "la tâche doit aller dans les Tâches libres du projet"
    assert_equal [ @user.id ], rec.recordable.assignee_ids
    assert_equal Date.new(2026, 11, 5), rec.recordable.due_on

    follow_redirect!
    assert_select "[data-testid=quick-task-done]", text: /Tâche ajoutée à « Verger nord »/
    assert_select "[data-testid=my-task] a", text: "Commander les tuteurs"
    # La ligne suivante part réglée comme celle-ci.
    assert_select "[data-testid=quick-task-project-select] option[selected]", text: "Verger nord"
  end

  test "un projet où je ne suis pas est refusé" do
    elsewhere = Project.create!(hub: @hub, name: "Secret", kind: "circle", creator: @other_one, access: "invite_only")
    elsewhere.install_tool!(kind: "todoset", name: "À faire", creator: @other_one)
    assert_no_difference -> { Todo.count } do
      create(title: "Intrusion", destination: "project", project_id: elsewhere.id)
    end
    assert_response :unprocessable_content
    assert_select "[data-testid=quick-task-errors]", text: /Choisis un projet/
  end

  test "sans titre, rien ne naît et le formulaire le dit" do
    assert_no_difference -> { PersonalReminder.count } do
      create(title: "  ", destination: "reminder")
    end
    assert_response :unprocessable_content
    assert_select "[data-testid=quick-task-errors]", text: /Écris d'abord/
  end

  # ── 2. Pour une réunion ────────────────────────────────────────────────────

  test "qui organise ajoute un point à l'ordre du jour de la réunion" do
    entry = meeting!("Cercle de novembre", 4.days.from_now, organisateur: @user)
    get my_tasks_popup_path
    assert_select "[data-testid=quick-task-meeting] option", text: /Cercle de novembre.*tu organises/

    assert_difference -> { entry.agenda_items.count }, 1 do
      create(title: "Budget plants 2027", destination: "meeting", schedule_entry_id: entry.id)
    end
    item = entry.agenda_items.order(:id).last
    assert_equal "Budget plants 2027", item.title
    assert_equal "point", item.kind
    assert_equal @user.id, item.owner_id
    assert_equal 0, entry.agenda_proposals.count

    follow_redirect!
    assert_select "[data-testid=quick-task-done]", text: /Point ajouté à l'ordre du jour de « Cercle de novembre »/
    assert_select "[data-testid=quick-task-done-link][href=?]", schedule_entry_path(entry.recording)
  end

  test "qui participe propose le point aux organisateurs" do
    entry = meeting!("Cercle de décembre", 10.days.from_now, organisateur: @other_one, participants: [ @user ])
    assert_difference -> { entry.agenda_proposals.count }, 1 do
      create(title: "Parler de la serre", destination: "meeting", schedule_entry_id: entry.id)
    end
    assert_equal 0, entry.agenda_items.count
    assert_equal @user, entry.agenda_proposals.last.author
    follow_redirect!
    assert_select "[data-testid=quick-task-done]", text: /Point proposé aux organisateurs/
  end

  test "une réunion passée, annulée ou où je n'ai aucun rôle n'est pas proposée" do
    meeting!("Passée", 2.days.ago, organisateur: @user)
    cancelled = meeting!("Annulée", 3.days.from_now, organisateur: @user)
    cancelled.update_columns(cancelled_at: Time.current)
    foreign = meeting!("Pas la mienne", 3.days.from_now, organisateur: @other_one)

    get my_tasks_popup_path
    assert_select "[data-testid=quick-task-no-meeting]"

    assert_no_difference -> { foreign.agenda_proposals.count + foreign.agenda_items.count } do
      create(title: "Forcé", destination: "meeting", schedule_entry_id: foreign.id)
    end
    assert_response :unprocessable_content
  end

  # ── 3. Rappel perso ────────────────────────────────────────────────────────

  test "un rappel perso apparaît dans « Mes rappels », se coche et se décoche" do
    assert_difference -> { PersonalReminder.count }, 1 do
      create(title: "Rappeler le notaire", destination: "reminder", due_on: Date.yesterday.iso8601)
    end
    reminder = PersonalReminder.last
    assert_equal [ @user, @hub ], [ reminder.user, reminder.hub ]

    get my_tasks_popup_path
    assert_select "[data-testid=my-reminders] [data-testid=my-reminder]", text: /Rappeler le notaire/
    assert_select "[data-testid=my-reminder-due].text-danger-700"

    patch toggle_personal_reminder_path(reminder, popup: "1")
    assert_redirected_to my_tasks_popup_path
    assert reminder.reload.completed?
    get my_tasks_popup_path
    assert_select "[data-testid=my-reminder]", count: 0

    get my_tasks_popup_path(completed: "1")
    assert_select "[data-testid=my-reminders-completed] [data-testid=my-reminder-completed]", text: /Rappeler le notaire/
    patch toggle_personal_reminder_path(reminder, popup: "1", completed: "1")
    assert_not reminder.reload.completed?
  end

  test "le rappel d'un autre est introuvable" do
    reminder = PersonalReminder.create!(user: @other_one, hub: @hub, title: "Le sien")
    patch toggle_personal_reminder_path(reminder)
    assert_response :not_found
    assert_not reminder.reload.completed?

    get my_tasks_popup_path
    assert_select "[data-testid=my-reminder]", count: 0
  end

  test "depuis la page pleine, la création revient sur la page avec un toast" do
    create({ title: "Arroser", destination: "reminder" }, popup: false)
    assert_redirected_to my_tasks_path(quick_destination: "reminder")
    # La page v1, lue en `?ancienne=1` : sans elle, le même chemin mène à l'écran React (le toast y passe aussi).
    get my_tasks_path(ancienne: 1, quick_destination: "reminder")
    assert_select "[data-testid=my-reminder]", text: /Arroser/
    assert_match "Rappel ajouté.", response.body
  end
end
