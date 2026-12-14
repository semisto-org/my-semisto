require "test_helper"

class SubtasksWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    list = Recording.compose!(bucket: @project, creator: @user, parent: set, recordable: Todolist.new, title: "Sprint")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: list, recordable: Todo.new, title: "Préparer le chantier")
  end

  test "add a subtask under a todo and complete it independently" do
    assert_difference -> { Todo.count }, 1 do
      post todo_subtasks_path(@todo), params: { todo: { title: "Commander les plants" } }
    end
    subtask = @todo.children.where(recordable_type: "Todo").first
    assert_not subtask.recordable.completed?

    patch todo_path(subtask)
    assert subtask.recordable.reload.completed?
    assert_not @todo.recordable.reload.completed?, "completing a subtask does not complete the parent"
  end

  # ISC-598 — la page tâche ADOPTE `shared/_subtask_list` (dette de la PR #427) :
  # la fiche carte offrait déjà l'édition en place, l'échéance et les assigné·e·s
  # à l'ajout, le glisser persisté — la page tâche rendait sa liste statique.

  test "la page tâche rend la liste de sous-tâches complète : glisser, échéance et assigné·e·s à l'ajout" do
    post todo_subtasks_path(@todo), params: { todo: { title: "Commander les plants" } }

    get todo_path(@todo, ancienne: 1)

    section = css_select("[data-testid=todo-subtasks-section]").first
    assert section.css("[data-testid=subtask-list]").first, "le partial partagé, pas une liste statique"
    porteur = section.css("[data-controller~=subtask-reorder]").first
    assert porteur, "le réordonnancement au glisser est branché"
    assert_equal reorder_todo_subtasks_path(@todo), porteur["data-subtask-reorder-url-value"]
    ajout = section.css("[data-testid=subtask-add-form]").first
    assert ajout, "l'ajout replié derrière son invite"
    assert ajout.css("input[name='todo[due_on]']").first, "l'échéance se pose À l'ajout"
    assert ajout.css("select[name='todo[assignee_ids][]']").first, "les assigné·e·s aussi"
  end

  test "l'ajout depuis la page tâche porte échéance et assigné·e·s" do
    post todo_subtasks_path(@todo),
         params: { todo: { title: "Semer", due_on: "2026-09-01", assignee_ids: [ @user.id ] } }

    subtask = @todo.children.where(recordable_type: "Todo").first
    assert_equal Date.new(2026, 9, 1), subtask.recordable.due_on
    assert_equal [ @user.id ], subtask.recordable.assignee_ids
  end

  # PASSE DU 2026-08-28 — « améliore la création/édition de sous-tâches ».

  test "l'ajout se fait par une LIGNE toujours visible, les détails repliés derrière" do
    get todo_path(@todo, ancienne: 1)

    section = css_select("[data-testid=todo-subtasks-section]").first
    formulaire = section.css("form[data-testid=subtask-add-form]").first
    assert formulaire, "le formulaire d'ajout est là, dépliant ou non"
    champ = formulaire.css("[data-testid=subtask-add-title]").first
    assert champ, "son champ de titre est VISIBLE d'emblée — pas derrière une invite"
    assert_nil champ.ancestors("details").first, "il ne vit dans aucun <details>"
    details = formulaire.css("details[data-testid=subtask-add]").first
    assert details, "l'échéance et les assigné·e·s restent repliées"
    assert details.css("input[name='todo[due_on]']").first
    assert details.css("select[name='todo[assignee_ids][]']").first
  end

  test "une sous-tâche se retire depuis la liste de son parent — corbeille, jamais destruction sèche" do
    post todo_subtasks_path(@todo), params: { todo: { title: "À retirer" } }
    sub = @todo.children.where(recordable_type: "Todo").first

    get todo_path(@todo, ancienne: 1)
    bouton = css_select("[data-testid=subtask-trash]").first
    assert bouton, "le panneau d'édition porte la sortie"
    assert_equal I18n.t("ui.subtask_trash_confirm", title: sub.title), bouton["data-turbo-confirm"],
      "toute suppression confirme (règle du 2026-08-05)"

    assert_no_difference -> { Recording.count } do
      delete todo_subtask_path(@todo, sub)
    end
    assert_equal "trashed", sub.reload.status, "elle part à la corbeille — récupérable"
    assert_empty @todo.children.where(recordable_type: "Todo").active
  end

  test "la corbeille d'une sous-tâche est bornée aux enfants du parent visé" do
    autre = Recording.compose!(bucket: @project, creator: @user, parent: @todo.parent,
                               recordable: Todo.new, title: "Voisine")
    post todo_subtasks_path(autre), params: { todo: { title: "Pas la tienne" } }
    etrangere = autre.children.where(recordable_type: "Todo").first

    delete todo_subtask_path(@todo, etrangere)

    assert_response :not_found
    assert_equal "active", etrangere.reload.status
  end

  # Le formulaire d'édition d'une tâche n'offrait QUE d'ajouter des sous-tâches :
  # celles qui existaient n'y apparaissaient pas. Corriger une faute ou cocher la
  # sous-tâche qu'on venait de finir demandait d'ouvrir la page de la tâche.
  test "le formulaire d'édition d'une tâche montre ET modifie ses sous-tâches existantes" do
    post todo_subtasks_path(@todo), params: { todo: { title: "Libellé fautif" } }
    sub = @todo.children.where(recordable_type: "Todo").first

    get todoset_path(@todo.ancestor_todoset, edition: @todo.id, ancienne: 1)
    assert_select "[data-testid=todo-edit-subtasks-existing]" do
      assert_select "input[name=?][value=?]", "todo[subtasks][#{sub.id}][title]", "Libellé fautif"
      assert_select "input[type=checkbox][name=?]", "todo[subtasks][#{sub.id}][completed]"
      assert_select "input[type=checkbox][name=?]", "todo[subtasks][#{sub.id}][trash]"
    end

    patch todo_path(@todo), params: { todo: {
      title: @todo.title, subtasks: { sub.id.to_s => { title: "Libellé corrigé", completed: "1" } } } }

    assert_equal "Libellé corrigé", sub.reload.title
    assert sub.recordable.reload.completed?

    patch todo_path(@todo), params: { todo: {
      title: @todo.title, subtasks: { sub.id.to_s => { title: "Libellé corrigé", completed: "0" } } } }
    assert_not sub.recordable.reload.completed?, "décocher rouvre — la case est le VRAI contrôle"

    patch todo_path(@todo), params: { todo: {
      title: @todo.title, subtasks: { sub.id.to_s => { title: "Libellé corrigé", trash: "1" } } } }
    assert_equal "trashed", sub.reload.status
  end

  test "une sous-tâche étrangère glissée dans le formulaire est ignorée en silence" do
    autre = Recording.compose!(bucket: @project, creator: @user, parent: @todo.parent,
                               recordable: Todo.new, title: "Voisine")
    post todo_subtasks_path(autre), params: { todo: { title: "Pas la tienne" } }
    etrangere = autre.children.where(recordable_type: "Todo").first

    patch todo_path(@todo), params: { todo: {
      title: @todo.title, subtasks: { etrangere.id.to_s => { title: "Détournée", trash: "1" } } } }

    assert_response :redirect
    assert_equal "Pas la tienne", etrangere.reload.title
    assert_equal "active", etrangere.status
  end

  test "le réordonnancement des sous-tâches d'une tâche persiste" do
    post todo_subtasks_path(@todo), params: { todo: { title: "Une" } }
    post todo_subtasks_path(@todo), params: { todo: { title: "Deux" } }
    une, deux = @todo.children.where(recordable_type: "Todo").order(:position).to_a

    patch reorder_todo_subtasks_path(@todo),
          params: { order: [ { id: deux.id, position: 0 }, { id: une.id, position: 1 } ] },
          as: :json

    assert_response :no_content
    assert_equal [ "Deux", "Une" ],
      @todo.children.where(recordable_type: "Todo").order(:position).map(&:title)
  end
end
