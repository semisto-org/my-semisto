require "test_helper"

# GLISSER POUR IMBRIQUER (2026-08-28, demande Michael) — déposer une tâche sur
# une autre en fait une SOUS-TÂCHE de celle-ci.
#
# Ce que la probe tient, et pourquoi :
#
#   1. LES RÈGLES VIVENT SUR LE MODÈLE. Cinq refus (soi-même, profondeur,
#      porteuse de sous-tâches, série, occurrence) sont vérifiés en appelant
#      `nest_under_todo!` DIRECTEMENT — pas par l'écran. C'est la leçon payée
#      trois fois ici (#731, #771, #782) : une règle posée dans un contrôleur
#      est une règle que l'API polymorphe et un POST forgé contournent.
#   2. LA RÉPONSE EST LA CONFIRMATION. Le cadre de la ligne déplacée est
#      RETIRÉ, celui de l'accueil est REJOUÉ avec son tiroir OUVERT sur la
#      sous-tâche qui arrive. Sans ça, on lâche une ligne et on ne sait pas où
#      elle est allée.
#   3. LE GESTE SE DÉFAIT. `unnest` ressort la sous-tâche dans la liste. Une
#      porte à sens unique, personne ne l'ose.
#   4. L'ÉCRAN NE MENT PAS. Les attributs `todo-host` / `todo-nestable` que lit
#      le contrôleur de glisser disent exactement ce que le modèle décidera —
#      une cible qui s'allume puis refuse est pire qu'une cible éteinte.
class TodoNestingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @liste = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                                recordable: Todolist.new, title: "Sprint")
    @hote = tache("Réparer la clôture")
    @tache = tache("Commander le grillage")
  end

  def tache(titre)
    Recording.compose!(bucket: @project, creator: @user, parent: @liste,
                       recordable: Todo.new, title: titre)
  end

  def entetes(id) = { "Turbo-Frame" => "todo_line_#{id}", "Accept" => "text/vnd.turbo-stream.html, text/html" }

  # ── Les règles, prises au modèle ────────────────────────────────────────────

  test "une tâche déposée sur une autre en devient la sous-tâche" do
    @tache.nest_under_todo!(@hote, actor: @user)

    assert_equal @hote.id, @tache.reload.parent_id
    assert_equal [ @tache.id ], @hote.children.where(recordable_type: "Todo").active.pluck(:id)
    assert_equal 0, @tache.position, "elle atterrit au pied du porteur"
  end

  test "une tâche ne s'imbrique pas dans elle-même" do
    assert_raises(ArgumentError) { @tache.nest_under_todo!(@tache, actor: @user) }
  end

  test "la profondeur est bornée à un cran : on ne range pas sous une sous-tâche" do
    @tache.nest_under_todo!(@hote, actor: @user)
    troisieme = tache("Tendre le fil")

    assert_raises(ArgumentError) { troisieme.nest_under_todo!(@tache.reload, actor: @user) }
    assert_equal @liste.id, troisieme.reload.parent_id
  end

  test "une tâche QUI PORTE des sous-tâches ne s'imbrique pas" do
    post todo_subtasks_path(@tache), params: { todo: { title: "Une sous-tâche" } }

    assert_raises(ArgumentError) { @tache.reload.nest_under_todo!(@hote, actor: @user) }
    assert_equal @liste.id, @tache.reload.parent_id, "ses enfants seraient tombés au deuxième cran"
  end

  test "une série ne s'imbrique pas — c'est un planning, pas du travail" do
    serie = tache("Arroser")
    serie.recordable.update!(due_on: Date.current, recurrence: "weekly", recurrence_role: "series")

    assert_raises(ArgumentError) { serie.nest_under_todo!(@hote, actor: @user) }
  end

  test "une occurrence ne s'imbrique pas — elle appartient à sa série" do
    occurrence = tache("Arroser lundi")
    occurrence.recordable.update!(recurrence_role: "instance")

    assert_raises(ArgumentError) { occurrence.nest_under_todo!(@hote, actor: @user) }
  end

  # ── Le geste, par l'écran ───────────────────────────────────────────────────

  test "imbriquer répond par le retrait de la ligne et le tiroir OUVERT de l'accueil" do
    patch nest_todo_path(@tache), params: { host_id: @hote.id }, headers: entetes(@tache.id)

    assert_response :success
    assert_equal @hote.id, @tache.reload.parent_id
    assert_select "turbo-stream[action=remove][target=?]", "todo_line_#{@tache.id}"
    assert_select "turbo-stream[action=replace][target=?]", "todo_line_#{@hote.id}"
    assert_select "template" do
      assert_select "[data-testid=todo-subtasks-drawer]", 1, "le tiroir s'ouvre sur ce qui vient d'arriver"
      assert_select "[data-testid=todo-subtask-row]", text: /Commander le grillage/
      assert_select "a[data-testid=todo-line-subtasks]", text: /0\/1/
    end
  end

  test "un refus du modèle rend 422, et rien ne bouge" do
    post todo_subtasks_path(@tache), params: { todo: { title: "Une sous-tâche" } }

    patch nest_todo_path(@tache), params: { host_id: @hote.id }, headers: entetes(@tache.id)

    assert_response :unprocessable_entity
    assert_equal @liste.id, @tache.reload.parent_id
  end

  # L'isolation qui compte est celle des HUBS : à l'intérieur d'un hub, un admin
  # voit les projets fermés à bon droit (précédent ISC-47), et lui refuser
  # l'imbrication serait plus étroit que « Déplacer », qui traverse déjà les
  # projets en emmenant le bucket. C'est donc la frontière INTER-HUBS qu'on tient
  # ici — celle qu'aucun rôle ne franchit.
  test "l'isolation inter-hubs tient : la tâche d'un autre hub n'accueille rien" do
    autre_hub = hubs(:catalunya)
    autre = Project.create!(hub: autre_hub, name: "Ailleurs", kind: "circle", creator: users(:two))
    set = autre.install_tool!(kind: "todoset", name: "To-dos", creator: users(:two)).root_recording
    liste = Recording.compose!(bucket: autre, creator: users(:two), parent: set,
                               recordable: Todolist.new, title: "Privée")
    etrangere = Recording.compose!(bucket: autre, creator: users(:two), parent: liste,
                                   recordable: Todo.new, title: "Pas la tienne")

    patch nest_todo_path(@tache), params: { host_id: etrangere.id }

    assert_response :not_found
    assert_equal @liste.id, @tache.reload.parent_id
  end

  # ── Le geste inverse ────────────────────────────────────────────────────────

  test "une sous-tâche ressort au rang de tâche, dans la liste de son porteur" do
    @tache.nest_under_todo!(@hote, actor: @user)

    patch unnest_todo_path(@tache), headers: entetes(@hote.id)

    assert_response :success
    assert_equal @liste.id, @tache.reload.parent_id
    assert_select "turbo-stream[action=replace][target=?]", "todo_line_#{@hote.id}"
    # Le flux qu'on avait oublié, et que la passe navigateur a attrapé : la ligne
    # promue doit REPARAÎTRE dans sa liste. Sans lui, la sous-tâche quittait le
    # tiroir et n'apparaissait nulle part — « où est passée ma tâche ? ».
    assert_select "turbo-stream[action=append][target=?]", "todo_container_#{@liste.id}"
    assert_select "turbo-stream[action=append] template li[data-todo-drag-id=?]", @tache.id.to_s
  end

  test "seule une sous-tâche se promeut" do
    assert_raises(ArgumentError) { @tache.unnest_to_list!(@liste, actor: @user) }
  end

  # ── L'écran ne ment pas ─────────────────────────────────────────────────────

  test "les lignes disent ce que le modèle décidera — accueil et imbricabilité" do
    porteuse = tache("Porte déjà des sous-tâches")
    post todo_subtasks_path(porteuse), params: { todo: { title: "Une" } }

    get todoset_path(@set, ancienne: 1)

    ligne = css_select("li[data-todo-drag-id='#{@tache.id}']").first
    assert_equal "true", ligne["data-todo-host"]
    assert_equal "true", ligne["data-todo-nestable"]

    avec_enfants = css_select("li[data-todo-drag-id='#{porteuse.id}']").first
    assert_equal "true", avec_enfants["data-todo-host"], "elle peut accueillir"
    assert_equal "false", avec_enfants["data-todo-nestable"], "mais elle ne s'imbrique pas"
  end

  # Au doigt, le drag HTML5 n'existe pas : un geste réservé à la souris n'est pas
  # un geste. Le menu ··· porte donc le même service.
  test "le menu ··· porte le jumeau du glisser, et l'offre seulement quand il marche" do
    get todoset_path(@set, ancienne: 1)
    assert_select "a[data-testid=todo-line-nest]", minimum: 1

    get todoset_path(@set, imbrication: @tache.id, ancienne: 1)
    assert_select "[data-testid=todo-nest-card]" do
      assert_select "form[action=?]", nest_todo_path(@tache)
      assert_select "select[name=host_id] option", text: "Réparer la clôture"
      assert_select "select[name=host_id] option", text: "Commander le grillage", count: 0
    end

    patch nest_todo_path(@tache), params: { host_id: @hote.id }
    assert_response :redirect
    assert_equal @hote.id, @tache.reload.parent_id
  end
end
