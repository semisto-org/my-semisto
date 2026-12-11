require "test_helper"

# #738 — le drag & drop du rang AU-DESSUS des tâches : les LISTES d'un todoset
# entre elles, les GROUPES dans leur liste. Le pattern maison, inchangé : le
# client PATCHe l'ordre COMPLET du conteneur relu du DOM vivant, le serveur ne
# positionne que ce qui lui appartient. Pas d'ADOPTION ici, contrairement aux
# tâches (ISC-613) : une liste ne change pas de todoset au glisser (c'est
# « Déplacer », #647) et un groupe ne change pas de liste.
class TodolistReorderTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @a = compose_list("Semis")
    @b = compose_list("Plantation")
    @c = compose_list("Récolte")
    @g1 = compose_group(@a, "Phase 1")
    @g2 = compose_group(@a, "Phase 2")
  end

  def compose_list(title)
    Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                       recordable: Todolist.new, title: title)
  end

  def compose_group(list, title)
    Recording.compose!(bucket: @project, creator: @user, parent: list,
                       recordable: TodoGroup.new, title: title,
                       position: list.landing_position_for("TodoGroup"))
  end

  def list_order
    @todoset.children.where(recordable_type: "Todolist").without_loose_todolist
            .active.order(:position, :created_at).map(&:title)
  end

  test "réordonner les LISTES : l'ordre PATCHé survit au rechargement" do
    patch reorder_todoset_todolists_path(@todoset), as: :json,
          params: { order: [ { id: @c.id, position: 0 }, { id: @a.id, position: 1 }, { id: @b.id, position: 2 } ] }
    assert_response :no_content
    assert_equal [ "Récolte", "Semis", "Plantation" ], list_order
    assert_equal [ 0, 1, 2 ], [ @c, @a, @b ].map { |l| l.reload.position }

    # Et l'écran rend bien ce nouvel ordre — la preuve du « survit au rechargement ».
    get todoset_path(@todoset, ancienne: 1)
    assert_response :success
    rendu = css_select("[data-todolist-drag-list-id]").map { |el| el["data-todolist-drag-list-id"].to_i }
    assert_equal [ @c.id, @a.id, @b.id ], rendu
  end

  test "une liste d'un AUTRE todoset est refusée et rien ne bouge" do
    autre_set = @project.install_tool!(kind: "todoset", name: "Plus tard", creator: @user).root_recording
    etrangere = Recording.compose!(bucket: @project, creator: @user, parent: autre_set,
                                   recordable: Todolist.new, title: "Ailleurs")
    patch reorder_todoset_todolists_path(@todoset), as: :json,
          params: { order: [ { id: etrangere.id, position: 0 }, { id: @a.id, position: 1 } ] }
    assert_response :not_found
    assert_equal autre_set.id, etrangere.reload.parent_id
    assert_nil @a.reload.position
  end

  test "une liste d'un autre HUB est refusée" do
    autre_hub = hubs(:catalunya)
    autre_user = User.create!(email_address: "pau-listes@example.cat", password: "password", full_name: "Pau")
    Membership.create!(user: autre_user, hub: autre_hub, role: "member")
    projet_cat = Project.create!(hub: autre_hub, name: "Cat", kind: "circle", creator: autre_user)
    set_cat = projet_cat.install_tool!(kind: "todoset", name: "Feina", creator: autre_user).root_recording
    liste_cat = Recording.compose!(bucket: projet_cat, creator: autre_user, parent: set_cat,
                                   recordable: Todolist.new, title: "Llista")
    patch reorder_todoset_todolists_path(@todoset), as: :json,
          params: { order: [ { id: liste_cat.id, position: 0 } ] }
    assert_response :not_found
    assert_nil liste_cat.reload.position
  end

  test "réordonner les GROUPES dans LEUR liste" do
    patch reorder_todolist_todo_groups_path(@a), as: :json,
          params: { order: [ { id: @g2.id, position: 0 }, { id: @g1.id, position: 1 } ] }
    assert_response :no_content
    assert_equal [ "Phase 2", "Phase 1" ], @a.todo_groups.map(&:title)
  end

  test "un groupe d'une AUTRE liste est refusé — le cross-conteneur ne passe pas" do
    etranger = compose_group(@b, "Phase B")
    patch reorder_todolist_todo_groups_path(@a), as: :json,
          params: { order: [ { id: etranger.id, position: 0 }, { id: @g1.id, position: 1 } ] }
    assert_response :not_found
    assert_equal @b.id, etranger.reload.parent_id
    assert_equal [ "Phase 1", "Phase 2" ], @a.todo_groups.map(&:title)
  end

  # ISC-888 (2026-09-02) — la vue en CARTES est en sommeil : le sélecteur a
  # quitté l'en-tête et `?display=cards` ne la réveille pas. Ce banc prouvait que
  # les deux vues partageaient l'ordre ; il prouve désormais que l'ordre tient
  # sur la vue qui reste, et que la vue endormie ne se rend plus — c'est la même
  # garantie, sur l'écran qui existe.
  test "l'ordre des listes tient, et ?display=cards ne réveille rien" do
    patch reorder_todoset_todolists_path(@todoset), as: :json,
          params: { order: [ { id: @b.id, position: 0 }, { id: @c.id, position: 1 }, { id: @a.id, position: 2 } ] }
    assert_response :no_content
    get todoset_path(@todoset, display: "cards", ancienne: 1)
    assert_response :success
    assert_select "[data-testid=todoset-cards]", 0
    titres = css_select("[data-testid=todolist-permalink]").map { |el| el.text.strip }
    assert_equal [ "Plantation", "Récolte", "Semis" ], titres.first(3)
  end

  test "contrat DOM : en-têtes saisissables, blocs identifiés, drag des tâches intact" do
    todo = Recording.compose!(bucket: @project, creator: @user, parent: @a,
                              recordable: Todo.new, title: "Une tâche")
    get todoset_path(@todoset, ancienne: 1)
    assert_response :success
    # Le conteneur des listes porte les DEUX contrôleurs : les gestes cohabitent.
    # `~=` prend UN mot à la fois : deux contrôleurs = deux clauses. Écrire
    # `~='todo-drag todolist-drag'` ne matche jamais rien (un sélecteur `~=`
    # dont la valeur contient une espace est vide par définition, CSS Selectors
    # niveau 4) — et un ordre d'écriture différent dans la vue casserait de
    # toute façon l'égalité stricte d'origine.
    assert_select "div[data-controller~='todo-drag'][data-controller~='todolist-drag']" \
                  "[data-todolist-drag-todoset-id='#{@todoset.id}']"
    # Chaque liste est une unité identifiée, saisissable par son en-tête.
    assert_select "div[data-todolist-drag-list-id='#{@a.id}']"
    assert_select "div[draggable=true][data-testid='todolist-drag-handle-#{@a.id}']"
    # Chaque groupe aussi, d'un rang plus bas.
    assert_select "div[data-todolist-drag-group-id='#{@g1.id}']"
    assert_select "div[draggable=true][data-testid='todo-group-drag-handle-#{@g1.id}']"
    # Non-régression ISC-613 : la ligne reste saisissable et les réceptacles sont là.
    assert_select "li[draggable=true][data-todo-drag-id='#{todo.id}']"
    assert_select "ul[data-todo-drag-container-id='#{@a.id}']"
    assert_select "ul[data-todo-drag-container-id='#{@g1.id}']"
  end

  test "un groupe créé atterrit au PIED via ORDERED_CHILD_TYPES" do
    g3 = nil
    assert_difference -> { @a.todo_groups.count }, 1 do
      post todolist_todo_groups_path(@a), params: { todo_group: { title: "Phase 3" } }
      g3 = @a.todo_groups.last
    end
    assert_equal "Phase 3", g3.title
    assert_equal [ "Phase 1", "Phase 2", "Phase 3" ], @a.todo_groups.map(&:title)
    assert_equal 2, g3.position
  end
end
