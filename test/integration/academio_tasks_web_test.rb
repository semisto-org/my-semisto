require "test_helper"

# 2026-10-28 (Michael) — Academy › Tâches : les tâches de toutes les sessions et
# du projet du pôle Academy, en un lieu, sans sortir de la lentille.
class AcademioTasksWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @taille = session_project("Taille d'hiver", starts_on: 10.days.from_now.to_date)
    @greffe = session_project("Greffe en fente", starts_on: 40.days.from_now.to_date)
    @hub.ensure_default_poles!
    @maison = Project.create!(hub: @hub, name: "Academy", kind: "circle", creator: @user,
                              pole: @hub.poles.find_by!(canonical_key: "academy"))
    @maison.project_memberships.create!(user: @user)

    tache(@taille, "Réserver la salle", assignee: @user)
    tache(@greffe, "Commander les porte-greffes")
    tache(@maison, "Préparer le catalogue 2027")
    faite = tache(@taille, "Envoyer le programme")
    faite.recordable.complete!(by: @user)
  end

  test "les tâches de toutes les sessions et du projet du pôle, par projet" do
    get academio_tasks_path
    assert_response :success
    assert_select "[data-testid=academio-tab-tasks][aria-current=page]", text: /Tâches/
    projets = css_select("[data-testid=academio-tasks-project] h2").map { |h| h.text.squish }
    assert_equal "Academy", projets.first
    assert_match(/Taille d'hiver/, projets.second)
    assert_select "[data-testid=academio-tasks-project] .todo-line", text: /Réserver la salle/
    assert_select "[data-testid=academio-tasks-project] .todo-line", text: /Commander les porte-greffes/
    assert_select "[data-testid=academio-tasks-project] .todo-line", text: /Préparer le catalogue 2027/
    assert_select "[data-testid=loose-completed-toggle]", text: /1/
  end

  # Michael (2026-10-28) — « pas d'avatars, pas de drag & drop entre listes, pas
  # de nouvelle liste ». Ce sont les listes de l'écran Tâches, avec leurs gestes.
  test "les listes de l'outil Tâches : avatars, glisser, menu de liste, nouvelle liste" do
    root = Academio::SessionTasks.todoset(@taille)
    list = Todolist.add_to!(root, creator: @user, title: "Logistique")
    TodoComposer.add!(list, creator: @user, attrs: { title: "Louer les sécateurs", assignee_ids: [ @user.id ] })

    get academio_tasks_path(session_id: @taille.id)
    assert_select "[data-testid=todo-line-assignee] img, [data-testid=todo-line-assignee] span", minimum: 1
    assert_select "[data-controller~=todo-drag][data-todolist-drag-todoset-id='#{root.id}']"
    assert_select "[data-todo-drag-container-id='#{list.id}']"
    assert_select "[data-testid=todolist-drag-handle-#{list.id}]", text: /Logistique/
    assert_select "[data-testid=academio-tasks-new-list]"
    # Le ··· de la liste se rouvre ICI, filtres gardés — pas dans le projet.
    assert_select "a[href=?]", academio_tasks_path(session_id: @taille.id, edition_liste: list.id, anchor: "edition-liste-#{list.id}")

    get academio_tasks_path(session_id: @taille.id, edition_liste: list.id)
    assert_select "[data-testid=todolist-edit-form]"
  end

  test "renommer une liste revient dans Academy, avec la session choisie" do
    root = Academio::SessionTasks.todoset(@taille)
    list = Todolist.add_to!(root, creator: @user, title: "Logistique")
    patch rename_todolist_path(list), params: { todolist: { title: "Logistique terrain" } },
                                      headers: { "HTTP_REFERER" => academio_tasks_url(session_id: @taille.id, edition_liste: list.id) }
    assert_redirected_to academio_tasks_path(session_id: @taille.id)
    assert_equal "Logistique terrain", list.reload.title

    # Hors de la lentille, rien ne change : on revient à l'écran To-dos.
    patch rename_todolist_path(list), params: { todolist: { title: "Logistique" } },
                                      headers: { "HTTP_REFERER" => "https://evil.example#{academio_tasks_path}" }
    assert_redirected_to todoset_path(root)
  end

  test "nouvelle liste dans une session, outil Tâches installé au besoin" do
    neuve = session_project("Semis d'automne", starts_on: 60.days.from_now.to_date)
    get academio_tasks_path(session_id: neuve.id)
    assert_select "[data-testid=academio-tasks-project]", 1
    assert_select "form[action=?]", lists_academio_tasks_path

    post lists_academio_tasks_path, params: { project_id: neuve.id, session_id: neuve.id, todolist: { title: "Avant la session" } }
    assert_redirected_to academio_tasks_path(session_id: neuve.id, anchor: "academio-tasks-project-#{neuve.id}")
    root = Academio::SessionTasks.todoset(neuve)
    assert_equal [ "Avant la session" ], root.children.where(recordable_type: "Todolist").without_loose_todolist.map(&:title)
  end

  test "glisser une tâche dans une autre liste de la session" do
    root = Academio::SessionTasks.todoset(@taille)
    a = Todolist.add_to!(root, creator: @user, title: "Avant")
    b = Todolist.add_to!(root, creator: @user, title: "Après")
    rec = TodoComposer.add!(a, creator: @user, attrs: { title: "Imprimer le programme" })
    get academio_tasks_path(session_id: @taille.id)
    assert_select "[data-todo-drag-id='#{rec.id}']"
    assert_select "[data-todo-drag-container-id='#{b.id}']"
  end

  test "filtrer : les miennes, et une session" do
    get academio_tasks_path(filtre: "miennes")
    assert_select "[data-testid=academio-tasks-project]", 1
    assert_select "[data-testid=academio-tasks-project] .todo-line", 1
    assert_select ".todo-line", text: /Réserver la salle/

    get academio_tasks_path(session_id: @greffe.id)
    assert_select "[data-testid=academio-tasks-project]", 1
    assert_select "[data-testid=academio-tasks-project] .todo-line", text: /Commander les porte-greffes/
    # Le filtre par session est le champ projet avec recherche.
    assert_select "[data-testid=academio-tasks-session-field][data-controller~=select-search]"
    assert_select "[data-testid=academio-tasks-session-select] option[selected][value='#{@greffe.id}']"
  end

  test "ajouter une tâche dans une session, et la cocher sans quitter Academy" do
    post academio_tasks_path, params: { project_id: @greffe.id, todo: { title: "Imprimer les fiches", due_on: Date.current + 5 } }
    assert_redirected_to academio_tasks_path
    rec = Recording.where(bucket: @greffe, recordable_type: "Todo").find_by!(title: "Imprimer les fiches")
    assert_equal Date.current + 5, rec.recordable.due_on

    patch todo_path(rec), headers: { "HTTP_REFERER" => academio_tasks_url }
    assert_redirected_to academio_tasks_url
    assert rec.recordable.reload.completed?
  end

  # 3e relecture #292 : la lentille confie à n'importe quel humain DU HUB, pas
  # d'un autre. Un id forgé d'un autre hub : tâche créée, aucune assignation,
  # aucune Notification pour lui.
  test "un utilisateur d'un autre hub n'est pas assigné ni notifié par la lentille" do
    etranger = User.create!(email_address: "etrangere@exemple.org", first_name: "Etrangere", last_name: "Exemple",
                            password: "secret-secret-1")
    hubs(:catalunya).memberships.create!(user: etranger, role: "member")
    collegue = User.create!(email_address: "collegue@exemple.org", first_name: "Collegue", last_name: "Exemple",
                            password: "secret-secret-1")
    @hub.memberships.create!(user: collegue, role: "member")

    assert_no_difference -> { Notification.where(recipient: etranger).count } do
      post academio_tasks_path, params: { project_id: @greffe.id,
                                          todo: { title: "Etiqueter", assignee_ids: [ etranger.id, collegue.id ] } }
    end
    rec = Recording.where(bucket: @greffe, recordable_type: "Todo").find_by!(title: "Etiqueter")
    assert_equal [ collegue.id ], rec.recordable.assignee_ids
    assert_empty TodoAssignment.where(user: etranger)
  end

  test "un projet hors Academy ne reçoit pas de tâche d'ici" do
    autre = Project.create!(hub: @hub, name: "Jardin des Sources", kind: "design", creator: @user)
    autre.project_memberships.create!(user: @user)
    post academio_tasks_path, params: { project_id: autre.id, todo: { title: "Intrus" } }
    assert_response :not_found
  end

  private

  def session_project(name, starts_on:)
    project = Project.create!(hub: @hub, name: name, kind: "academy", creator: @user, starts_on: starts_on)
    project.project_memberships.create!(user: @user)
    project
  end

  def tache(project, title, assignee: nil)
    list = Academio::SessionTasks.todoset!(project, creator: @user).loose_todolist!(creator: @user)
    TodoComposer.add!(list, creator: @user, attrs: { title: title, assignee_ids: [ assignee&.id ].compact })
  end
end
