require "application_system_test_case"

# #738 — le geste RÉEL au navigateur : saisir une liste par son en-tête, saisir
# un groupe par le sien, et vérifier que l'ordre survit au rechargement. Le
# drag & drop HTML5 n'est pas pilotable par le drag natif de Selenium ; on
# synthétise donc les DragEvent avec un vrai DataTransfer — le contrôleur
# Stimulus, le `fetch` et le serveur sont, eux, les vrais.
class TodolistDragTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    # Le hub COURANT par défaut (le premier de ses adhésions) : la session du
    # navigateur n'a pas de porte de bascule à visiter en GET.
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @a = compose_list("Semis")
    @b = compose_list("Plantation")
    @c = compose_list("Récolte")
    @g1 = compose_group(@a, "Préparer le sol")
    @g2 = compose_group(@a, "Mettre en terre")
    compose_todo(@a, "Trier les graines")
    compose_todo(@b, "Creuser les trous")
    sign_in_as @user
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

  def compose_todo(list, title)
    Recording.compose!(bucket: @project, creator: @user, parent: list,
                       recordable: Todo.new, title: title)
  end

  # Un glisser HTML5 complet : dragstart sur la poignée, dragover puis drop sur
  # la cible, dragend. `clientY` vise la moitié HAUTE de la cible → dépôt AVANT
  # elle (la règle du contrôleur).
  def drag(from_selector, to_selector)
    page.execute_script(<<~JS, find(from_selector), find(to_selector))
      const [from, to] = [arguments[0], arguments[1]]
      const dt = new DataTransfer()
      const rect = to.getBoundingClientRect()
      const at = { clientY: rect.top + 2, clientX: rect.left + 2, bubbles: true, cancelable: true, dataTransfer: dt }
      from.dispatchEvent(new DragEvent("dragstart", { bubbles: true, cancelable: true, dataTransfer: dt }))
      to.dispatchEvent(new DragEvent("dragover", at))
      to.dispatchEvent(new DragEvent("drop", at))
      from.dispatchEvent(new DragEvent("dragend", { bubbles: true, dataTransfer: dt }))
    JS
  end

  def list_order
    @todoset.children.where(recordable_type: "Todolist").without_loose_todolist
            .active.order(:position, :created_at).map(&:title)
  end

  test "une LISTE se saisit par son en-tête et son ordre survit au rechargement" do
    visit todoset_path(@todoset, ancienne: 1)
    assert_selector "[data-todolist-drag-list-id='#{@a.id}']"
    screenshot_fullpage("738-todoset-avant")

    # « Récolte » (dernière) se dépose AVANT « Semis » (première).
    drag "[data-testid='todolist-drag-handle-#{@c.id}']", "[data-testid='todolist-drag-handle-#{@a.id}']"

    # Le PATCH est parti et a été encaissé : on attend l'état en base.
    assert_eventually([ "Récolte", "Semis", "Plantation" ]) { list_order }

    # Puis la preuve du rechargement : l'écran rend le nouvel ordre.
    visit todoset_path(@todoset, ancienne: 1)
    rendu = all("[data-todolist-drag-list-id]").map { |el| el["data-todolist-drag-list-id"].to_i }
    assert_equal [ @c.id, @a.id, @b.id ], rendu
    screenshot_fullpage("738-todoset-apres")
  end

  # Retour d'usage du 2026-09-30 — « déplacer une liste ne fonctionne pas ».
  # Le lâcher n'était accepté que sur la bande de 32 px de l'EN-TÊTE voisin ;
  # lâchée sur ses TÂCHES, là où l'œil vise, la liste revenait sans rien dire.
  test "une LISTE lâchée sur les TÂCHES d'une autre liste s'y range" do
    visit todoset_path(@todoset, ancienne: 1)
    tache = @b.children.where(recordable_type: "Todo").first
    # « Récolte » se dépose sur la tâche de « Plantation » — sa première ligne,
    # dans la moitié haute du bloc, donc AVANT lui.
    drag "[data-testid='todolist-drag-handle-#{@c.id}']", "li[data-todo-drag-id='#{tache.id}']"

    assert_eventually([ "Semis", "Récolte", "Plantation" ]) { list_order }
    # Le filet d'atterrissage ne survit pas au geste.
    assert_no_selector "[data-testid='todolist-drop-line']"
  end

  test "un GROUPE se réordonne dans SA liste" do
    visit todoset_path(@todoset, ancienne: 1)
    drag "[data-testid='todo-group-drag-handle-#{@g2.id}']", "[data-testid='todo-group-drag-handle-#{@g1.id}']"
    assert_eventually([ "Mettre en terre", "Préparer le sol" ]) { @a.todo_groups.map(&:title) }

    visit todoset_path(@todoset, ancienne: 1)
    rendu = all("[data-todolist-drag-group-id]").map { |el| el["data-todolist-drag-group-id"].to_i }
    assert_equal [ @g2.id, @g1.id ], rendu
  end

  test "déposer un groupe sur une AUTRE liste ne le déplace pas" do
    visit todoset_path(@todoset, ancienne: 1)
    ordre_initial = @a.todo_groups.map(&:title)
    # Le groupe est traîné jusqu'à l'en-tête d'une AUTRE liste : refus propre —
    # rien ne bouge, ni au DOM ni en base.
    drag "[data-testid='todo-group-drag-handle-#{@g1.id}']", "[data-testid='todolist-drag-handle-#{@b.id}']"
    sleep 0.5 # laisser la chance à un PATCH indu de partir
    assert_equal @a.id, @g1.reload.parent_id
    assert_equal ordre_initial, @a.todo_groups.map(&:title)
    assert_equal [ "Semis", "Plantation", "Récolte" ], list_order
  end

  test "le drag des TÂCHES (ISC-613) ne régresse pas — les deux gestes cohabitent" do
    visit todoset_path(@todoset, ancienne: 1)
    tache = @b.children.where(recordable_type: "Todo").first
    # La tâche de « Plantation » se dépose dans « Semis » : c'est le geste
    # ISC-613, inchangé, sur un écran qui porte désormais AUSSI le drag de listes.
    drag "li[data-todo-drag-id='#{tache.id}']", "[data-todo-drag-container-id='#{@a.id}']"
    assert_eventually(@a.id) { tache.reload.parent_id }
    # Et les listes n'ont pas bougé : le geste tâche n'a pas volé l'autre.
    assert_equal [ "Semis", "Plantation", "Récolte" ], list_order
  end

  # Le PATCH est un `fetch` que Capybara n'attend pas : on scrute l'état en base
  # jusqu'à ce qu'il porte la valeur attendue — puis on affirme, pour que
  # l'échec dise ce qui a été lu au lieu d'un « timeout » muet.
end
