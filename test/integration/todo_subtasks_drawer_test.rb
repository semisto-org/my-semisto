require "test_helper"

# LE TIROIR DES SOUS-TÂCHES (2026-08-28) — demande de Michael : « dans une liste
# de to-dos, un élément cliquable qui affiche directement les sous-tâches et
# permet de les clore depuis cette vue ».
#
# Ce que la probe tient, et pourquoi chaque point a coûté quelque chose :
#
#   1. LA PASTILLE EST LA POIGNÉE. Elle comptait « 1/2 » sans rien faire ; c'est
#      elle qui déplie, sur l'écran To-dos comme sur la page de liste.
#   2. L'ÉTAT VIT DANS L'URL (`sous_taches[]`), par tâche : déplier l'une ne
#      déplie pas la voisine, et le lien se partage.
#   3. COCHER DEPUIS LE TIROIR répond par le CADRE DE LA LIGNE PARENTE — pas
#      celui de la sous-tâche, qui n'existe pas sur cet écran. Sans ça, Turbo
#      cherchait un cadre absent de la réponse et la ligne restait périmée.
#   4. LE TIROIR RESTE OUVERT après le geste : l'état de vue repart en champs
#      cachés, sinon le tiroir se referme sous les doigts à chaque case cochée.
#   5. LES PASTILLES SURVIVENT au rejeu du cadre. Elles ne survivaient PAS avant
#      cette passe — `@subtask_counts` n'était posé que par `todosets#show`, si
#      bien que cocher une tâche effaçait « 1/2 » et le compteur de commentaires
#      jusqu'au rechargement suivant.
class TodoSubtasksDrawerTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                                recordable: Todolist.new, title: "Sprint")
    @task = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                recordable: Todo.new, title: "Réparer la clôture")
    @first_one = subtask("Acheter le grillage")
    @second_one = subtask("Poser les piquets")
  end

  def subtask(title)
    post todo_subtasks_path(@task), params: { todo: { title: title } }
    @task.children.where(recordable_type: "Todo").order(:created_at).last
  end

  def request_headers = { "Turbo-Frame" => "todo_line_#{@task.id}", "Accept" => "text/vnd.turbo-stream.html, text/html" }

  test "la pastille des sous-tâches est le lien qui déplie le tiroir" do
    get todoset_path(@set, ancienne: 1)

    assert_select "[data-testid=todo-subtasks-drawer]", 0, "au repos, aucun tiroir n'est déplié"
    badge = css_select("a[data-testid=todo-line-subtasks]").first
    assert badge, "la pastille est un LIEN, pas un décor"
    assert_includes badge["href"], "sous_taches%5B%5D=#{@task.id}"
    assert_equal "todo_line_#{@task.id}", badge["data-turbo-frame"], "elle déplie DANS le cadre de sa ligne"
    assert_equal "false", badge["aria-expanded"]
    assert_equal "0/2", badge.text.strip
  end

  test "déplié, le tiroir montre les sous-tâches et leur case ronde — sur les deux écrans" do
    [ todoset_path(@set, sous_taches: [ @task.id ], ancienne: 1), todolist_path(@selected_list, sous_taches: [ @task.id ], ancienne: 1) ].each do |path|
      get path

      drawer = css_select("[data-testid=todo-subtasks-drawer]").first
      assert drawer, "le tiroir est déplié sur #{path}"
      assert_equal [ "Acheter le grillage", "Poser les piquets" ],
                   drawer.css("[data-testid=todo-subtask-row] a").map { |a| a.text.strip }
      assert_includes drawer.css("[data-testid=todo-subtask-check]").first["class"], "rounded-full",
                      "une sous-tâche porte la case RONDE, jamais la carrée d'une tâche"
      assert_equal "true", css_select("a[data-testid=todo-line-subtasks]").first["aria-expanded"]
    end
  end

  test "le tiroir d'une tâche n'engage pas celui de sa voisine" do
    neighbour = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                 recordable: Todo.new, title: "Autre")
    post todo_subtasks_path(neighbour), params: { todo: { title: "Sous-tâche voisine" } }

    get todoset_path(@set, sous_taches: [ @task.id ], ancienne: 1)

    assert_select "[data-testid=todo-subtasks-drawer]", 1
    assert_select "[data-testid=todo-subtasks-drawer]#todo_subtasks_#{@task.id}"
  end

  test "cocher depuis le tiroir répond par le cadre du PARENT, tiroir encore ouvert et pastilles à jour" do
    patch todo_path(@first_one), params: { sous_taches: [ @task.id ] }, headers: request_headers

    assert_response :success
    assert @first_one.recordable.reload.completed?, "la sous-tâche est cochée"
    assert_not @task.recordable.reload.completed?, "cocher une sous-tâche n'achève pas la tâche"
    assert_select "turbo-stream[action=replace][target=?]", "todo_line_#{@task.id}"
    assert_select "template" do
      assert_select "[data-testid=todo-subtasks-drawer]", 1, "le tiroir revient OUVERT"
      assert_select "a[data-testid=todo-line-subtasks]", text: /1\/2/
    end
  end

  test "ajouter depuis le tiroir revient par le cadre de la ligne, la sous-tâche en place" do
    assert_difference -> { @task.children.where(recordable_type: "Todo").count }, 1 do
      post todo_subtasks_path(@task),
           params: { todo: { title: "Tendre le fil" }, sous_taches: [ @task.id ] }, headers: request_headers
    end

    assert_select "turbo-stream[action=replace][target=?]", "todo_line_#{@task.id}"
    assert_select "template" do
      assert_select "[data-testid=todo-subtask-row] a", text: "Tendre le fil"
      assert_select "a[data-testid=todo-line-subtasks]", text: /0\/3/
    end
  end

  test "sans cadre, cocher depuis le tiroir reste une redirection — le sans-JS n'est pas cassé" do
    patch todo_path(@first_one), params: { sous_taches: [ @task.id ] },
          headers: { "Referer" => todoset_path(@set, sous_taches: [ @task.id ]) }

    assert_redirected_to todoset_path(@set, sous_taches: [ @task.id ])
    assert @first_one.recordable.reload.completed?
  end

  # « La totale » agrège dix todosets : elle n'a ni cadre de ligne ni état de vue
  # à porter. Sa pastille reste donc INERTE — une poignée qui ne déplie rien
  # serait un bouton qui ment (#598).
  test "l'agrégat garde une pastille inerte" do
    get my_tasks_popup_path
    assert_response :success
    assert_select "a[data-testid=todo-line-subtasks]", 0
  end
end
