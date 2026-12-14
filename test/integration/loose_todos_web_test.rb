require "test_helper"

# ISC-598 — les tâches LIBRES (parité basecamp.com/5) : on jette une tâche en
# tête de l'outil To-dos SANS choisir de liste. La matière est une todolist
# SYSTÈME par todoset (`todolists.loose`), cachée en tant que liste — le
# pattern Recording tient, tout hérite, et seul l'écran la présente autrement.
class LooseTodosWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
  end

  test "le bloc des tâches libres se rend en tête de l'outil, même sans aucune liste" do
    get todoset_path(@todoset, ancienne: 1)

    assert_response :success
    bloc = css_select("[data-testid=loose-todos]").first
    assert bloc, "le bloc vit sur l'écran To-dos, au-dessus des listes"
    champ = bloc.css("[data-testid=loose-todo-input]").first
    assert champ, "création en une frappe : un champ nu, Entrée crée"
    form = bloc.css("[data-testid=loose-todo-form]").first
    assert_equal todoset_todos_path(@todoset), form["action"],
      "le jet poste sous le TODOSET — aucune liste à choisir"
  end

  test "jeter une tâche sans liste : la liste système naît au premier jet, cachée en tant que liste" do
    assert_difference -> { Todolist.where(loose: true).count } => 1, -> { Todo.count } => 1 do
      post todoset_todos_path(@todoset), params: { todo: { title: "Appeler la commune" } }
    end

    liste = @todoset.loose_todolist
    assert liste, "la todolist système existe désormais"
    assert liste.recordable.loose?, "et porte le drapeau système"
    tache = liste.children.where(recordable_type: "Todo").first
    assert_equal "Appeler la commune", tache.title
    assert_redirected_to todoset_path(@todoset, tache_libre: 1)

    # La racine des Tâches mène à React : la page v1 se lit en `?ancienne=1`.
    get response.location, params: { ancienne: 1 }
    bloc = css_select("[data-testid=loose-todos]").first
    assert_includes bloc.text, "Appeler la commune", "la tâche libre se lit dans le bloc de tête"
    # Cachée EN TANT QUE liste : pas d'en-tête de liste « Tâches libres ».
    assert_select "h2 a", text: I18n.t("ui.taches_libres"), count: 0
  end

  test "un second jet réutilise la liste système" do
    post todoset_todos_path(@todoset), params: { todo: { title: "Première" } }

    assert_no_difference -> { Todolist.count } do
      assert_difference -> { Todo.count }, 1 do
        post todoset_todos_path(@todoset), params: { todo: { title: "Seconde" } }
      end
    end
    assert_equal 2, @todoset.loose_todolist.children.where(recordable_type: "Todo").count
  end

  test "la liste système ne compte ni dans les listes ni dans les destinations de déplacement" do
    post todoset_todos_path(@todoset), params: { todo: { title: "Libre" } }
    sprint = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Sprint")
    tache = Recording.compose!(bucket: @project, creator: @user, parent: sprint,
                               recordable: Todo.new, title: "Rangée")

    get todoset_path(@todoset, deplacement: tache.id, ancienne: 1)

    assert_select "h2 a", text: "Sprint"
    assert_select "h2 a", text: I18n.t("ui.taches_libres"), count: 0
    # Chez eux, les tâches libres vivent AU-DESSUS des listes. #791 — on compare
    # DANS la zone de résultats : la barre de gestes groupés, en tête de page,
    # nomme les listes de destination bien avant qu'elles ne se rendent.
    resultats = response.body.split("data-print-content").last
    assert resultats.index("loose-todos") < resultats.index("Sprint"),
      "le bloc de tête précède les listes"
    form = css_select("[data-testid=todo-move-form]").first
    assert form, "le déplacement s'ouvre en place"
    assert_no_match I18n.t("ui.taches_libres"), form.to_html,
      "le picker n'offre que les listes visibles — pas la liste système"
  end

  test "une tâche libre se coche, et ses accomplies passent sous le pli du bloc" do
    post todoset_todos_path(@todoset), params: { todo: { title: "Vite fait" } }
    liste = @todoset.loose_todolist
    tache = liste.children.where(recordable_type: "Todo").first

    patch todo_path(tache)
    assert tache.recordable.reload.completed?

    get todoset_path(@todoset, ancienne: 1)
    bloc = css_select("[data-testid=loose-todos]").first
    assert bloc.css("[data-testid=loose-completed-toggle]").first, "la ligne repliée dit ce qu'elle cache"
    assert_not_includes bloc.css("ul").first&.text.to_s, "Vite fait"

    get todoset_path(@todoset, completed: [ liste.id ], ancienne: 1)
    bloc = css_select("[data-testid=loose-todos]").first
    assert_includes bloc.text, "Vite fait", "dépliée, l'accomplie se relit"
  end

  test "la page d'une tâche libre ne montre pas la liste système en fil d'Ariane" do
    post todoset_todos_path(@todoset), params: { todo: { title: "Sans liste" } }
    tache = @todoset.loose_todolist.children.where(recordable_type: "Todo").first

    get todo_path(tache, ancienne: 1)

    assert_response :success
    assert_no_match I18n.t("ui.taches_libres"), response.body,
      "chez eux, une tâche libre n'est « dans » aucune liste — le fil saute la liste système"
  end

  test "le clone d'un gabarit garde la liste système cachée" do
    post todoset_todos_path(@todoset), params: { todo: { title: "À reprendre" } }

    clone = Project.create_from_template(@project, hub: @hub, name: "Cercle bis", creator: @user)
    set_clone = clone.tools.find_by(kind: "todoset").root_recording
    liste_clone = set_clone.loose_todolist
    assert liste_clone, "les tâches libres du gabarit restent des tâches libres"
    assert liste_clone.recordable.loose?
    assert_equal [ "À reprendre" ], liste_clone.children.where(recordable_type: "Todo").map(&:title)
  end
end
