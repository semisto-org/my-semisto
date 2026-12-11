require "test_helper"

# #649 — les GROUPES de tâches sont des ENTITÉS (décision Michael, 2026-08-05,
# option 1) : un `TodoGroup` recordable, enfant de liste et parent des tâches,
# et non plus une chaîne portée par chaque tâche (`Todo#group_name`).
#
# Ce que la chaîne interdisait, et qui se teste ici : créer un groupe VIDE — donc
# nommer la phase AVANT de savoir ce qu'elle contiendra, ce que fait leur « Add a
# group » (VISUAL-SPEC §20).
class TodoGroupsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @set, recordable: Todolist.new, title: "Sprint")
  end

  def creer_groupe(titre)
    post todolist_todo_groups_path(@list), params: { todo_group: { title: titre } }
    Recording.where(recordable_type: "TodoGroup").order(:created_at).last
  end

  test "un groupe naît VIDE et s'affiche — ce que la chaîne interdisait" do
    groupe = creer_groupe("Phase 1")
    assert_redirected_to todoset_path(@set)
    assert_equal @list.id, groupe.parent_id, "un groupe est enfant de sa LISTE"
    assert_equal 0, groupe.children.count, "et il naît vide"

    get todoset_path(@set, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=todo-group-title]", text: "Phase 1"
  end

  test "une tâche naît DANS le groupe et l'écran la range dessous" do
    groupe = creer_groupe("Phase 1")

    post todolist_todos_path(groupe), params: { todo: { title: "Designer la home" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last
    assert_equal groupe.id, todo.parent_id, "le conteneur d'une tâche peut être un groupe"
    assert_equal @list.id, todo.ancestor_todolist.id
    assert_equal @set.id, todo.ancestor_todoset.id,
      "le todoset est à TROIS crans d'une tâche groupée — `parent.parent` désignait la liste"

    get todoset_path(@set, ancienne: 1)
    corps = response.body
    assert corps.index("Phase 1") < corps.index("Designer la home"),
      "la tâche se rend SOUS l'en-tête de son groupe"
  end

  test "les non groupées se rendent AVANT les groupes" do
    post todolist_todos_path(@list), params: { todo: { title: "À plat" } }
    groupe = creer_groupe("Phase 1")
    post todolist_todos_path(groupe), params: { todo: { title: "Dans le groupe" } }

    get todoset_path(@set, ancienne: 1)
    # #791 — on compare les positions DANS la zone de résultats, pas dans la page
    # entière : la barre de gestes groupés, en tête, nomme les conteneurs de
    # destination (donc « Phase 1 ») bien avant que les listes ne se rendent.
    # Le sujet du test est l'ordre des lignes ; son oracle doit l'être aussi.
    corps = response.body.split("data-print-content").last
    assert corps.index("À plat") < corps.index("Phase 1"),
      "un groupe est un conteneur DANS la liste — il ne précède pas ce qui n'y est pas rangé"
  end

  test "le camembert et le pli des accomplies comptent les tâches GROUPÉES" do
    groupe = creer_groupe("Phase 1")
    post todolist_todos_path(groupe), params: { todo: { title: "Faite" } }
    faite = Recording.where(recordable_type: "Todo").order(:created_at).last
    faite.recordable.update!(completed: true)

    assert_equal 1, @list.list_todos.active.count, "`list_todos` traverse les groupes"

    # #792 — cette liste est ENTIÈREMENT cochée, donc repliée par défaut depuis
    # que « Afficher les listes terminées » existe. Le sujet du test est le pli
    # DANS la liste : on demande donc explicitement à la voir.
    get todoset_path(@set, completed_lists: "1", ancienne: 1)
    assert css_select("[data-testid=todolist-completed-toggle-#{@list.id}]").any?,
      "l'accomplie d'un groupe compte dans le pli de la LISTE"
  end

  test "le menu d'en-tête de liste porte « Ajouter un groupe »" do
    get todoset_path(@set, ancienne: 1)

    entree = css_select("[data-testid=todolist-menu-add-group]").first
    assert entree, "leur « Add a group » (§20) — au même groupe qu'« Insérer une tâche »"
    assert_equal todoset_path(@set, nouveau_groupe: @list.id, anchor: "nouveau-groupe-#{@list.id}", ancienne: 1),
      entree["href"]

    get todoset_path(@set, nouveau_groupe: @list.id, ancienne: 1)
    form = css_select("[data-testid=todo-group-new-form]").first
    assert form, "le champ s'ouvre en place, sous l'en-tête"
    assert_equal todolist_todo_groups_path(@list), form["action"]
  end

  test "un groupe se RENOMME depuis son propre grip" do
    groupe = creer_groupe("Phase 1")

    get todoset_path(@set, ancienne: 1)
    edit = css_select("[data-testid=todo-group-menu-edit]").first
    assert edit, "le grip d'un groupe porte Modifier, comme celui d'une liste"

    get todoset_path(@set, edition_groupe: groupe.id, ancienne: 1)
    form = css_select("[data-testid=todo-group-edit-form]").first
    assert_equal todo_group_path(groupe), form["action"]
    assert_equal "Phase 1", form.css("input[name='todo_group[title]']").first["value"]

    patch todo_group_path(groupe), params: { todo_group: { title: "Montée" } }
    assert_equal "Montée", groupe.reload.title
  end

  test "archiver un groupe l'emmène AVEC ses tâches (spine, EN BLOC)" do
    groupe = creer_groupe("Phase 1")
    post todolist_todos_path(groupe), params: { todo: { title: "Emportée" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last

    patch archive_recording_path(groupe), params: { retour: "todoset" }
    assert_redirected_to todoset_path(@set)

    assert_equal "archived", groupe.reload.status
    assert_equal "archived", todo.reload.status,
      "ISC-363 : sinon la recherche et l'API montrent des actives sous un parent invisible"

    get todoset_path(@set, ancienne: 1)
    assert_equal 0, css_select("[data-testid=todo-group-title]").size, "le groupe a quitté l'écran"
  end

  test "archiver un groupe depuis le cadre de sa liste ne retire PAS la liste" do
    groupe = creer_groupe("Phase 1")

    # Le grip d'un groupe vit dans le cadre `todolist_<id>` de sa liste : la
    # requête porte l'id de ce cadre, pas celui du groupe.
    patch archive_recording_path(groupe), params: { retour: "todoset" },
          headers: { "Turbo-Frame" => "todolist_#{@list.id}", "Accept" => "text/vnd.turbo-stream.html, text/html" }
    assert_redirected_to todoset_path(@set),
      "la redirection laisse Turbo extraire le bloc de liste re-rendu, le groupe en moins"
    assert_equal "archived", groupe.reload.status
    assert_equal "active", @list.reload.status, "seul le groupe s'en va"
  end

  test "les groupes s'ajoutent au PIED, dans leur ordre de création" do
    creer_groupe("Phase 1")
    creer_groupe("Phase 2")
    creer_groupe("Phase 3")

    assert_equal [ "Phase 1", "Phase 2", "Phase 3" ], @list.todo_groups.map(&:title)
    assert_equal [ 0, 1, 2 ], @list.todo_groups.map(&:position),
      "une position posée parmi des NULL trierait le nouveau EN TÊTE (NULLS LAST)"
  end

  test "une tâche DÉJÀ écrite se déplace dans un groupe (T-g étendue)" do
    groupe = creer_groupe("Phase 1")
    post todolist_todos_path(@list), params: { todo: { title: "À ranger" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last

    get todoset_path(@set, deplacement: todo.id, ancienne: 1)
    valeurs = css_select("[data-testid=todo-move-form] select option").map { |o| o["value"] }
    assert_includes valeurs, groupe.id.to_s,
      "sans les groupes au menu, seules les tâches À NAÎTRE pourraient y entrer"

    patch move_recording_path(todo), params: { destination_parent_id: groupe.id, retour: "todoset" }
    assert_redirected_to todoset_path(@set)
    assert_equal groupe.id, todo.reload.parent_id
  end

  test "un groupe est un recordable de la spine, comme les autres" do
    assert_includes Recording::RECORDABLE_TYPES, "TodoGroup"
    groupe = creer_groupe("Phase 1")
    assert_equal "groupe de tâches", TodoGroup.model_name.human,
      "nommé en français : la spine mélange 35 types à l'écran"
    assert_equal @project.id, groupe.bucket_id, "isolé par hub comme tout recording"
  end
end
