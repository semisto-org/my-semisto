require "test_helper"

# #784 — la POPUP « Mes tâches ». Chez eux, l'onglet de la barre du bas n'ouvre
# pas un panneau de 320 px qui montre six lignes : il ouvre un overlay large qui
# porte l'ÉCRAN COMPLET — onglets, filtre, bascule de l'email hebdo, « À suivre »,
# les tâches groupées projet → liste, et les tâches terminées. On y travaille
# sans jamais quitter la page où l'on était.
class MyTasksPopupTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Plantation")
    @table = @project.install_tool!(kind: "card_table", name: "Cartes", creator: @user).root_recording
    @column = @table.children.find { |c| c.recordable_type == "CardColumn" && !c.recordable.done? }
  end

  def task(title, due_on: nil, completed: false)
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                             recordable: Todo.new(due_on: due_on), title: title)
    rec.recordable.assignees << @user
    rec.recordable.complete!(by: @user) if completed
    rec
  end

  def card(title)
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @column,
                             recordable: Card.new, title: title)
    rec.recordable.assignees << @user
    rec
  end

  # --- A/B. La coquille et son en-tête ---------------------------------------

  test "la popup est un overlay, chargé dans sa propre frame" do
    get my_tasks_popup_path
    assert_response :success
    assert_select "turbo-frame#my-tasks-popup [data-testid=my-tasks-popup]", 1
    assert_select "turbo-frame#my-tasks-popup-content", 1
    assert_select "[data-testid=my-tasks-popup-close]", 1
    # Hors de tout layout : une frame qui rapporterait l'en-tête et la barre du
    # bas empilerait une seconde barre du bas DANS la popup.
    assert_select "footer", 0
  end

  test "la popup porte le titre, les deux onglets, le filtre et la bascule d'email" do
    get my_tasks_popup_path
    assert_select "#my-tasks-popup-title", text: I18n.t("my_bar.tasks")
    assert_select "[data-testid=my-tasks-tab-mine]"
    assert_select "[data-testid=my-tasks-tab-assigned]"
    assert_select "[data-testid=my-tasks-filter]"
    assert_select "[data-testid=weekly-tasks-toggle]"
  end

  # Les onglets et le filtre visent la frame INTÉRIEURE : basculer ou filtrer ne
  # ferme pas la modale et ne navigue pas la page de fond.
  test "les onglets et le filtre restent DANS la popup" do
    get my_tasks_popup_path
    assert_select "[data-testid=my-tasks-tab-assigned][data-turbo-frame=?]", "my-tasks-popup-content"
    assert_select "form[data-turbo-frame=?] [data-testid=my-tasks-filter]", "my-tasks-popup-content"
  end

  test "l'onglet « Ce que j'ai confié » se rend dans la popup" do
    entrusted = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                 recordable: Todo.new, title: "Déléguée à l'autre")
    @project.project_memberships.find_or_create_by!(user: @other_one)
    TodoAssignment.create!(todo_id: entrusted.recordable_id, user: @other_one, assigner: @user)

    get my_tasks_popup_path(tab: "assigned")
    assert_response :success
    assert_select "[data-testid=my-tasks-popup]", 1
    assert_select "[data-testid=assigned-task]", 1
    assert_select "[data-testid=my-tasks-tab-assigned][aria-current=page]"
  end

  # --- C. « À suivre » --------------------------------------------------------

  test "la phrase de « À suivre » reste affichée même quand la section est pleine" do
    chosen = task("Commander les greffons")
    patch toggle_up_next_path(chosen)

    get my_tasks_popup_path
    assert_select "[data-testid=up-next-item]", 1
    assert_select "[data-testid=up-next-blank]", 1,
                  "chez eux la phrase est permanente : c'est elle qui apprend le geste"
    assert_match "↑", response.body
  end

  # La flèche ne doit pas fermer la popup : elle revient sur le CONTENU.
  test "la flèche ↑ depuis la popup revient sur le contenu de la popup" do
    t = task("À prioriser")
    patch toggle_up_next_path(t, popup: "1")
    assert_redirected_to my_tasks_popup_path
    assert_equal 1, UpNextItem.where(user: @user).count
  end

  test "la flèche ↑ hors popup garde son comportement d'avant" do
    t = task("À prioriser")
    patch toggle_up_next_path(t)
    assert_response :redirect
    refute_match(/popup/, response.location.to_s)
  end

  # --- D. Groupement projet → liste ------------------------------------------

  test "les tâches sont groupées par projet puis par liste, avec l'échéance sur la ligne" do
    task("En retard", due_on: Date.current - 3)
    card("Une carte à trier")

    get my_tasks_popup_path
    assert_select "[data-testid=my-tasks-project-name]", text: @project.name
    assert_select "[data-testid=my-tasks-sublist]", text: "Plantation"
    assert_select "[data-testid=my-tasks-sublist]",
                  text: I18n.t("ui.my_tasks_card_table", column: @column.recordable.display_name)
    assert_select "[data-testid=my-task][data-kind=todo]", 1
    assert_select "[data-testid=my-task][data-kind=card]", 1
    # L'échéance dépassée se signale sur la ligne (le groupe par date a disparu).
    assert_select "[data-testid=my-task-due].text-danger-700", 1
    assert_select "[data-testid=my-tasks-group]", 0
  end

  test "une to-do se coche depuis la popup, une carte n'a pas de case" do
    task("Cochable")
    card("Pas cochable")
    get my_tasks_popup_path
    assert_select "[data-testid=my-task][data-kind=todo] [data-testid=my-task-complete]", 1
    assert_select "[data-testid=my-task][data-kind=card] [data-testid=my-task-complete]", 0
  end

  test "l'état vide de la popup dit qu'il n'y a rien à faire" do
    get my_tasks_popup_path
    assert_match(/#{Regexp.escape(I18n.t("ui.aucune_tache_assignee"))}/, response.body)
  end

  # --- E. Les tâches terminées ------------------------------------------------

  test "le lien déplie les tâches terminées dans la popup, sans navigation" do
    task("Ouverte")
    task("Terminée hier", completed: true)

    get my_tasks_popup_path
    assert_select "[data-testid=my-tasks-show-completed]", 1
    assert_select "[data-testid=my-tasks-completed]", 0

    get my_tasks_popup_path(completed: "1")
    assert_select "[data-testid=my-tasks-completed]", 1
    assert_select "[data-testid=my-tasks-hide-completed]", 1
    assert_select "[data-testid=my-task-completed]", 1
    assert_match "Terminée hier", response.body
  end

  test "les terminées sont les miennes, dans ce hub, les plus récentes d'abord" do
    old = task("Vieille", completed: true)
    old.recordable.update!(completed_at: 10.days.ago)
    recent = task("Récente", completed: true)
    recent.recordable.update!(completed_at: 1.hour.ago)
    # Celle d'un autre ne m'appartient pas.
    others = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                recordable: Todo.new, title: "Terminée par autrui")
    others.recordable.assignees << @other_one
    others.recordable.complete!(by: @other_one)

    get my_tasks_popup_path(completed: "1")
    body = response.body
    assert body.index("Récente") < body.index("Vieille"), "la plus récente en tête"
    assert_no_match(/Terminée par autrui/, body)
  end

  test "les terminées sont plafonnées à 50" do
    55.times { |i| task("Terminée #{i}", completed: true) }
    assert_equal 50, MyTasksQuery.new(@user, @hub).completed_recordings.size
  end

  # --- La page pleine montre exactement la même chose --------------------------

  test "la page pleine /my/tasks rend le même contenu que la popup" do
    task("Partagée")
    get my_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=my-tasks-project-name]", text: @project.name
    assert_select "[data-testid=my-tasks-sublist]", text: "Plantation"
    assert_select "[data-testid=my-tasks-show-completed]", 1
    # Mais pas la coquille de modale : la page reste une page.
    assert_select "[data-testid=my-tasks-popup]", 0
  end

  # --- Le filtre porte sur TOUT le contenu affiché ----------------------------

  test "le filtre de la popup réduit « À suivre » ET les groupes" do
    kept = task("Greffons à commander")
    task("Paillage du verger")
    patch toggle_up_next_path(kept)

    get my_tasks_popup_path(q: "paillage")
    assert_select "[data-testid=up-next-item]", 0, "« À suivre » est filtrée aussi"
    assert_match "Paillage du verger", response.body
    assert_no_match(/Greffons à commander/, response.body)
  end

  # --- #866 : les liens qui SORTENT de la popup portent `_top` ----------------
  #
  # Régression de #784/#854 : le contenu de la popup vit dans
  # `<turbo-frame id="my-tasks-popup-content">`, et Turbo fait naviguer DANS le
  # cadre courant tout lien qui n'en désigne pas un autre. Les deux liens qui
  # mènent hors de l'écran cherchaient donc ce cadre dans la page cible, ne l'y
  # trouvaient pas, et remplaçaient la liste par « Content missing ».
  #
  # On assert le MARQUAGE, pas un aller-retour Turbo — et surtout le COUPLE
  # sortant-en-`_top` / interne-dans-la-popup : tout envoyer en `_top` ferait
  # passer un test qui ne regarderait que les sortants, en cassant les gestes
  # internes.

  test "le titre d'une tâche sort de la popup en _top, sans emporter la liste" do
    task("Paillage du verger")

    get my_tasks_popup_path
    assert_response :success
    assert_select "[data-testid=my-task] a[data-turbo-frame=?]", "_top", { count: 1 },
      "le titre mène hors du cadre : sans `_top`, Turbo rend « Content missing »"
    # Le contre-poids : un geste INTERNE vise toujours le cadre de la popup.
    assert_select "[data-testid=my-tasks-tab-assigned][data-turbo-frame=?]", "my-tasks-popup-content", { count: 1 },
      "les onglets doivent RESTER dans la popup — sinon on a tout envoyé en `_top`"
  end

  test "le titre d'un élément confié sort lui aussi en _top" do
    entrusted = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                 recordable: Todo.new, title: "Déléguée à l'autre")
    @project.project_memberships.find_or_create_by!(user: @other_one)
    TodoAssignment.create!(todo_id: entrusted.recordable_id, user: @other_one, assigner: @user)

    get my_tasks_popup_path(tab: "assigned")
    assert_response :success
    assert_select "[data-testid=assigned-task] a[data-turbo-frame=?]", "_top"
  end

  test "la page pleine garde ces deux liens vivants" do
    task("Paillage du verger")

    get my_tasks_path(ancienne: 1)
    assert_response :success
    rec = @selected_list.children.find_by(recordable_type: "Todo")
    assert_select "[data-testid=my-task] a[href=?]", "/app/projects/#{@project.id}/todos/#{rec.id}"
  end

  # --- 2026-11-27 (Michael) : cliquer une tâche mène à l'endroit où elle se modifie.
  # Avec l'écran React, c'est la page de la tâche (la liste React n'ouvre plus d'édition rapide).

  test "le titre d'une tâche ouvre sa page React" do
    rec = task("Pailler les fruitiers")

    get my_tasks_popup_path
    assert_select "[data-testid=my-task-open][href=?][data-turbo-frame=_top]", "/app/projects/#{@project.id}/todos/#{rec.id}", text: "Pailler les fruitiers"
  end

  test "une tâche libre ouvre aussi sa page React" do
    free = @todoset.loose_todolist!(creator: @user)
    rec = Recording.compose!(bucket: @project, creator: @user, parent: free,
                             recordable: Todo.new, title: "Appeler la pépinière")
    rec.recordable.assignees << @user

    get my_tasks_popup_path
    assert_select "[data-testid=my-task-open][href=?]", "/app/projects/#{@project.id}/todos/#{rec.id}"
  end

  test "sans écran React (second outil Tâches), le titre garde le lien v1 en édition rapide" do
    second = @project.install_tool!(kind: "todoset", name: "Tâches bis", creator: @user).root_recording
    list2 = Recording.compose!(bucket: @project, creator: @user, parent: second,
                                recordable: Todolist.new, title: "Bis")
    rec = Recording.compose!(bucket: @project, creator: @user, parent: list2,
                             recordable: Todo.new, title: "Tâche bis")
    rec.recordable.assignees << @user
    assert_nil LinkV2.app_path(rec)

    get my_tasks_popup_path
    link = todolist_path(list2, edition: rec.id, anchor: "edition-#{rec.id}", ancienne: 1)
    assert_select "[data-testid=my-task-open][href=?][data-turbo-frame=_top]", link, text: "Tâche bis"

    # La destination v1 rend bien le formulaire d'édition À LA PLACE de la ligne.
    get todolist_path(list2, edition: rec.id, ancienne: 1)
    assert_response :success
    assert_select "li#edition-#{rec.id}[data-testid=todo-edit] textarea[name=?]", "todo[title]", text: "Tâche bis"
  end

  test "une sous-tâche ou une tâche terminée ouvre la page de la tâche" do
    mother = task("Préparer la plantation")
    daughter = Recording.compose!(bucket: @project, creator: @user, parent: mother,
                               recordable: Todo.new, title: "Commander les tuteurs")
    daughter.recordable.assignees << @user
    done = task("Tracer les lignes", completed: true)

    get my_tasks_popup_path(completed: "1")
    assert_select "[data-testid=my-task-open][href=?]", "/app/projects/#{@project.id}/todos/#{daughter.id}"
    assert_select "[data-testid=my-task-open][href=?]", "/app/projects/#{@project.id}/todos/#{done.id}"
  end

  test "une carte ouvre sa fiche" do
    c = card("Semis de printemps")

    get my_tasks_popup_path
    assert_select "[data-testid=my-task-open][href=?]", card_path(c)
  end
end
