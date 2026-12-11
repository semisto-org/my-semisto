require "test_helper"

class MyTasksAndCalendarTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "My Tasks lists open to-dos assigned to me across the hub" do
    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    list = Recording.compose!(bucket: @project, creator: @user, parent: set, recordable: Todolist.new, title: "Sprint")
    todo = Recording.compose!(bucket: @project, creator: @user, parent: list, recordable: Todo.new(due_on: Date.current), title: "Planter le pommier")
    todo.recordable.assignees << @user

    get my_tasks_path(ancienne: 1)
    assert_response :success
    assert_match "Planter le pommier", response.body
  end

  # 1178 — « Up Next » : regroupement par échéance (En retard / Aujourd'hui / À venir / Sans date).
  # #784 — le groupement par ÉCHÉANCE a disparu au profit de projet → liste,
  # celui de Basecamp. L'échéance ne disparaît pas pour autant : elle reste sur
  # la LIGNE, et une échéance dépassée s'y signale.
  test "My Tasks groupe les tâches assignées par projet puis par liste" do
    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    list = Recording.compose!(bucket: @project, creator: @user, parent: set, recordable: Todolist.new, title: "Sprint")
    {
      "Tâche en retard" => Date.current - 2,
      "Tâche du jour" => Date.current,
      "Tâche à venir" => Date.current + 5,
      "Tâche sans date" => nil
    }.each do |title, due|
      rec = Recording.compose!(bucket: @project, creator: @user, parent: list, recordable: Todo.new(due_on: due), title: title)
      rec.recordable.assignees << @user
    end

    get my_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=my-tasks-project-name]", text: @project.name
    assert_select "[data-testid=my-tasks-sublist]", text: "Sprint"
    # Les anciens groupes d'échéance ne doivent plus exister nulle part.
    assert_select "[data-testid=my-tasks-group]", 0
    # complétion inline présente (bouton patch sur la tâche)
    assert_select "[data-testid=my-task-complete]", { minimum: 4 }
    # L'échéance vit sur la ligne, la dépassée en rouge.
    assert_select "[data-testid=my-task-due]", { minimum: 3 }
    assert_select "[data-testid=my-task-due].text-danger-700", { minimum: 1 }
    assert_match "Tâche en retard", response.body
    assert_match "Tâche sans date", response.body
  end

  test "the global calendar lists schedule entries across the hub" do
    schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: Time.current, all_day: true), title: "Chantier participatif")

    get calendar_path(ancienne: 1)
    assert_response :success
    assert_match "Chantier participatif", response.body
  end
end
