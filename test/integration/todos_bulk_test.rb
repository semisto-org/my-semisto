require "test_helper"

# #791 — les gestes GROUPÉS de l'outil To-dos. L'issue le dit : replanifier un
# chantier en décalant vingt échéances à la main est le geste le plus coûteux de
# l'outil. Chaque action groupée appelle le MÊME code que sa version unitaire —
# une version en masse qui oublierait une garde serait une porte dérobée.
class TodosBulkTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Printemps")
    @other_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                      recordable: Todolist.new, title: "Automne")
    @tasks = 3.times.map do |i|
      Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                         recordable: Todo.new(due_on: Date.new(2026, 9, 1) + i),
                         title: "Tâche #{i}")
    end
  end

  def bulk(action, **params)
    post bulk_todoset_todos_path(@todoset), params: { bulk_action: action, ids: @tasks.map(&:id), **params }
  end

  # LE geste de l'issue.
  test "décaler de 7 jours décale les trois échéances" do
    bulk("shift", days: 7)
    assert_equal [ Date.new(2026, 9, 8), Date.new(2026, 9, 9), Date.new(2026, 9, 10) ],
                 @tasks.map { |t| t.recordable.reload.due_on }
    # La racine des Tâches mène à React : la page v1 se lit en `?ancienne=1`.
    get response.location, params: { ancienne: 1 }
    assert_match "3 tâches décalées", response.body
  end

  # Inventer une échéance à une tâche qui n'en a pas serait décider à sa place.
  test "une tâche sans échéance n'est pas touchée par un décalage" do
    without = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                              recordable: Todo.new, title: "Sans date")
    post bulk_todoset_todos_path(@todoset), params: { bulk_action: "shift", days: 7, ids: [ without.id ] }
    assert_nil without.recordable.reload.due_on
    # La racine des Tâches mène à React : la page v1 se lit en `?ancienne=1`.
    get response.location, params: { ancienne: 1 }
    assert_match "Aucune tâche décalée", response.body
  end

  test "poser une échéance sur tout le lot" do
    bulk("due", due_on: "2026-10-15")
    assert_equal [ Date.new(2026, 10, 15) ] * 3, @tasks.map { |t| t.recordable.reload.due_on }
  end

  test "assigner tout le lot" do
    other = users(:two)
    @project.project_memberships.find_or_create_by!(user: other)
    bulk("assign", assignee_ids: [ other.id ])
    assert_equal [ [ other.id ] ] * 3, @tasks.map { |t| t.recordable.reload.assignee_ids }
  end

  test "déplacer le lot vers une autre liste" do
    bulk("move", target_id: @other_list.id)
    assert_equal [ @other_list.id ] * 3, @tasks.map { |t| t.reload.parent_id }
  end

  test "déplacer vers un GROUPE, comme le geste unitaire sait le faire" do
    group = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                recordable: TodoGroup.new, title: "Verger")
    bulk("move", target_id: group.id)
    assert_equal [ group.id ] * 3, @tasks.map { |t| t.reload.parent_id }
  end

  test "archiver le lot" do
    bulk("archive")
    assert_equal [ "archived" ] * 3, @tasks.map { |t| t.reload.status }
  end

  # Règle Michael du 2026-08-05, tenue par le SERVEUR : une confirmation qui ne
  # vit que dans un dialogue client n'est pas une confirmation.
  test "la corbeille sans confirmation est refusée" do
    bulk("trash")
    assert_equal [ "active" ] * 3, @tasks.map { |t| t.reload.status }
    # La racine des Tâches mène à React : la page v1 se lit en `?ancienne=1`.
    get response.location, params: { ancienne: 1 }
    assert_match "demande une confirmation", response.body
  end

  test "la corbeille confirmée passe" do
    bulk("trash", confirmed: "1")
    assert_equal [ "trashed" ] * 3, @tasks.map { |t| t.reload.status }
  end

  # Le fil d'activité doit lire comme si les gestes avaient été faits un par un.
  test "chaque tâche touchée pose son événement" do
    assert_difference -> { Event.where(action: "archived").count }, 3 do
      bulk("archive")
    end
  end

  test "un geste inconnu ou une sélection vide ne fait rien" do
    post bulk_todoset_todos_path(@todoset), params: { bulk_action: "exploser", ids: @tasks.map(&:id) }
    assert_equal [ "active" ] * 3, @tasks.map { |t| t.reload.status }
    # La racine des Tâches mène à React : la page v1 se lit en `?ancienne=1`.
    get response.location, params: { ancienne: 1 }
    assert_match "Aucune tâche sélectionnée", response.body
  end

  # La sélection est relue par la VISIBILITÉ, jamais prise du client : un id
  # d'un autre projet ne doit pas entrer dans le lot.
  test "une tâche d'un autre todoset ne peut pas être emportée" do
    elsewhere = Project.create!(hub: @hub, name: "Ailleurs", kind: "circle", creator: @user)
    elsewhere.project_memberships.find_or_create_by!(user: @user)
    other_set = elsewhere.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    other_list = Recording.compose!(bucket: elsewhere, creator: @user, parent: other_set,
                                     recordable: Todolist.new, title: "Là-bas")
    foreign = Recording.compose!(bucket: elsewhere, creator: @user, parent: other_list,
                                   recordable: Todo.new(due_on: Date.new(2026, 9, 1)), title: "Pas à toi")

    post bulk_todoset_todos_path(@todoset),
         params: { bulk_action: "shift", days: 7, ids: @tasks.map(&:id) + [ foreign.id ] }
    assert_equal Date.new(2026, 9, 1), foreign.recordable.reload.due_on, "elle n'appartient pas à ce todoset"
  end

  test "la page porte les cases et la barre" do
    get todoset_path(@todoset, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=todo-select-box]", 3
    assert_select "[data-testid=todos-bulk-bar]"
    assert_select "[data-testid=todos-bulk-shift]"
  end

  # Une accomplie est du travail fini, une série est un planning : ni l'une ni
  # l'autre n'entre dans un lot.
  test "les accomplies et les séries n'ont pas de case" do
    @tasks.first.recordable.complete!(by: @user)
    get todoset_path(@todoset, ancienne: 1)
    assert_select "[data-testid=todo-select-box]", 2
  end

  # 3e relecture #292 : l'assignation en masse tient la borne AVANT d'écrire.
  test "assigner en masse un utilisateur d'un autre hub : alerte, aucune assignation, aucune notification" do
    foreign = User.create!(email_address: "etrangere@exemple.org", first_name: "Etrangere", last_name: "Exemple",
                            password: "secret-secret-1")
    hubs(:catalunya).memberships.create!(user: foreign, role: "member")
    assert_no_difference -> { Notification.where(recipient: foreign).count } do
      bulk("assign", assignee_ids: [ @user.id, foreign.id ])
    end
    assert_response :redirect
    assert_equal I18n.t("flash.todos.assignees_not_members"), flash[:alert]
    assert(@tasks.all? { |t| t.recordable.reload.assignee_ids.empty? })
  end
end
