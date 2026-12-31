require "test_helper"

# Une échéance est UNE date (Michael, 2026-10-27 : « je ne comprends pas ce
# principe de plage de dates. Une échéance c'est une date fixe. »). La plage
# start+due (it. 3, ISC-482, ISC-895) est retirée : le formulaire ne propose
# plus qu'un champ, la ligne, la page tâche et les calendriers ne lisent que
# `due_on`, et toute écriture (écran, API, Nova) efface `starts_on`. Les
# anciennes tâches à plage gardent leur date de FIN comme échéance.
class TodosSingleDueDateTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                                recordable: Todolist.new, title: "Sprint")
    # Une semaine PLEINE du mois courant, pour que la grille l'affiche.
    @monday = Date.current.beginning_of_month.beginning_of_week(:monday) + 7
  end

  # Une tâche d'AVANT : `starts_on` posé en base, comme en prod.
  def compose_legacy_range(title: "Semaine de chantier")
    todo = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                              recordable: Todo.new(due_on: @monday + 4), title: title)
    todo.recordable.update_column(:starts_on, @monday)
    todo
  end

  test "le formulaire n'a qu'UN champ de date sous « Échéance »" do
    get todoset_path(@set, nouvelle_tache: @selected_list.id, ancienne: 1)
    form = css_select("[data-testid=todo-add-form]").first
    assert form.css("input[name='todo[due_on]']").one?
    assert_empty form.css("input[name='todo[starts_on]']"), "plus de champ « Du (facultatif) »"
    assert_not_includes form.text, "facultatif"
  end

  test "la page tâche n'a qu'un champ de date, et lit l'échéance seule" do
    todo = compose_legacy_range
    get todo_path(todo, ancienne: 1)
    assert_response :success
    assert_empty css_select("input[name='todo[starts_on]']")
    assert css_select("input[name='todo[due_on]']").any?
  end

  test "toute sauvegarde efface le début : écran, API" do
    todo = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                              recordable: Todo.new(starts_on: @monday, due_on: @monday + 2), title: "Neuve")
    assert_nil todo.recordable.reload.starts_on, "le modèle n'écrit plus de plage"

    legacy = compose_legacy_range
    patch todo_path(legacy), params: { todo: { title: legacy.title, starts_on: @monday.to_s, due_on: (@monday + 4).to_s }, contexte: "todoset" }
    assert_nil legacy.recordable.reload.starts_on
    assert_equal @monday + 4, legacy.recordable.due_on, "l'échéance garde la date de FIN"
  end

  test "la ligne d'une ancienne tâche à plage ne montre que l'échéance" do
    compose_legacy_range
    get todoset_path(@set, ancienne: 1)
    badge = css_select("[data-testid=todo-line-due]").first
    assert_equal (@monday + 4).strftime("%d/%m"), badge.text.strip
    assert_not_includes badge.text, "→"
  end

  test "au calendrier, une ancienne plage n'est plus un bandeau : une pastille au jour d'échéance" do
    compose_legacy_range
    get calendar_path(show: "events_tasks", view: "calendar", month: @monday.strftime("%Y-%m"), ancienne: 1)
    assert_response :success
    assert_empty css_select("[data-testid=cal-band-todo]")
    assert_includes response.body, "Semaine de chantier"
  end

  test "l'API ne pose ni ne sérialise plus de début" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    post "/api/v1/recordings", headers: auth, params: {
      type: "Todo", project_id: @project.id, parent_id: @selected_list.id, title: "Par la spine",
      starts_on: @monday.to_s, due_on: (@monday + 1).to_s
    }
    assert_response :created
    id = JSON.parse(response.body).dig("recording", "id")
    assert_nil Recording.find(id).recordable.starts_on

    get "/api/v1/recordings/#{id}", headers: auth
    todo = JSON.parse(response.body).dig("recording", "todo")
    assert_equal (@monday + 1).to_s, todo["due_on"]
    assert_not todo.key?("starts_on")
  end
end
