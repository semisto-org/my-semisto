require "test_helper"

# ISC-613 — le drag & drop des tâches : le client PATCHe l'ordre COMPLET du
# conteneur relu du DOM (le pattern ISC-126 des sous-tâches), le serveur ADOPTE
# un id étranger (reparentage `move_to_list!`) avant de le positionner. Et le
# confort ISC-612 : le déclencheur d'ajout est un lien bleu, le formulaire se
# replie à Échap (contrat DOM — le geste clavier lui-même est vérifié au
# navigateur).
class TodoReorderTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @list_a = compose_list("Semis")
    @list_b = compose_list("Plantation")
    @group = Recording.compose!(bucket: @project, creator: @user, parent: @list_a,
                                recordable: TodoGroup.new, title: "Phase 1")
    @t1 = compose_todo(@list_a, "Un")
    @t2 = compose_todo(@list_a, "Deux")
    @t3 = compose_todo(@list_a, "Trois")
  end

  def compose_list(title)
    Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                       recordable: Todolist.new, title: title)
  end

  def compose_todo(list, title)
    Recording.compose!(bucket: @project, creator: @user, parent: list,
                       recordable: Todo.new, title: title)
  end

  def active_order(container)
    container.children.where(recordable_type: "Todo").active.order(:position, :created_at).map(&:title)
  end

  test "réordonner dans une liste : l'ordre PATCHé survit au rechargement" do
    patch reorder_todolist_todos_path(@list_a), as: :json,
          params: { order: [ { id: @t3.id, position: 0 }, { id: @t1.id, position: 1 }, { id: @t2.id, position: 2 } ] }
    assert_response :no_content
    assert_equal [ "Trois", "Un", "Deux" ], active_order(@list_a)
  end

  test "lâcher dans une AUTRE liste : adoption (reparentage) + position" do
    patch reorder_todolist_todos_path(@list_b), as: :json,
          params: { order: [ { id: @t2.id, position: 0 } ] }
    assert_response :no_content
    assert_equal @list_b.id, @t2.reload.parent_id
    assert_equal 0, @t2.position
    assert_equal @project.id, @t2.bucket_id
    # Le départ se renumérote par son propre appel — l'ordre des deux est libre.
    patch reorder_todolist_todos_path(@list_a), as: :json,
          params: { order: [ { id: @t1.id, position: 0 }, { id: @t3.id, position: 1 } ] }
    assert_response :no_content
    assert_equal [ "Un", "Trois" ], active_order(@list_a)
  end

  test "lâcher dans un GROUPE de la liste (#649)" do
    patch reorder_todolist_todos_path(@group), as: :json,
          params: { order: [ { id: @t1.id, position: 0 } ] }
    assert_response :no_content
    assert_equal @group.id, @t1.reload.parent_id
  end

  test "un id invisible (autre hub) est refusé et rien ne bouge" do
    other_hub = hubs(:catalunya)
    other_user = User.create!(email_address: "pau-reorder@example.cat", password: "password", full_name: "Pau")
    Membership.create!(user: other_user, hub: other_hub, role: "member")
    cat_project = Project.create!(hub: other_hub, name: "Cat", kind: "circle", creator: other_user)
    set_cat = cat_project.install_tool!(kind: "todoset", name: "Feina", creator: other_user).root_recording
    cat_list = Recording.compose!(bucket: cat_project, creator: other_user, parent: set_cat,
                                   recordable: Todolist.new, title: "Llista")
    todo_cat = Recording.compose!(bucket: cat_project, creator: other_user, parent: cat_list,
                                  recordable: Todo.new, title: "Fora")

    patch reorder_todolist_todos_path(@list_a), as: :json,
          params: { order: [ { id: todo_cat.id, position: 0 }, { id: @t1.id, position: 1 } ] }
    assert_response :not_found
    assert_equal cat_list.id, todo_cat.reload.parent_id
    assert_nil @t1.reload.position
  end

  test "le conteneur doit être une liste ou un groupe" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    patch reorder_todolist_todos_path(board), as: :json,
          params: { order: [ { id: @t1.id, position: 0 } ] }
    assert_response :not_found
  end

  test "contrat DOM de l'écran To-dos : lignes saisissables, réceptacles, lien bleu, Échap câblé" do
    @t1.recordable.complete!(by: @user)
    get todoset_path(@todoset, ancienne: 1)
    assert_response :success
    # Les ACTIVES se saisissent, l'accomplie non.
    assert_select "li[draggable=true][data-todo-drag-id='#{@t2.id}']"
    assert_select "li[draggable=true][data-todo-drag-id='#{@t1.id}']", count: 0
    # Chaque conteneur est un réceptacle — la liste ET son groupe.
    assert_select "ul[data-todo-drag-container-id='#{@list_a.id}']"
    assert_select "ul[data-todo-drag-container-id='#{@group.id}']"
    # ISC-612 — le déclencheur est un lien BLEU (text-link), et le <details>
    # porte le contrôleur du repli à Échap.
    assert_select "summary[data-testid=todo-add-trigger].text-link"
    assert_select "details[data-testid=todo-add][data-controller~=todo-add]"
  end

  test "contrat DOM de la page de liste : mêmes réceptacles" do
    get todolist_path(@list_a, ancienne: 1)
    assert_response :success
    assert_select "ul[data-todo-drag-container-id='#{@list_a.id}']"
    assert_select "ul[data-todo-drag-container-id='#{@group.id}']"
    assert_select "li[draggable=true][data-todo-drag-id='#{@t2.id}']"
  end
end
