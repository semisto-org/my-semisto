require "application_system_test_case"

# #784 — le geste RÉEL : l'onglet « Mes tâches » de la barre du bas ouvre un
# overlay large, et tout se fait dedans. C'est la seule preuve qui compte pour
# cette issue — le contrat DOM est couvert par l'intégration ; ici on vérifie
# que la modale s'ouvre vraiment, qu'on y travaille sans la fermer, et qu'elle
# se ferme par ✕ comme par Échap.
class MyTasksPopupTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    # Le hub COURANT par défaut : la session du navigateur n'a pas de porte de
    # bascule à visiter en GET.
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Plantation")
    @task = task("Commander les greffons")
    task("Pailler les fraisiers")
    sign_in_as @user
  end

  def task(title)
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                             recordable: Todo.new, title: title)
    rec.recordable.assignees << @user
    rec
  end

  def open_popup
    visit calendar_path(ancienne: 1) # une page de fond quelconque : on ne doit jamais la quitter
    find("[data-testid=tray-toggle-tasks]").click
    assert_selector "[data-testid=my-tasks-popup]", visible: true
  end

  test "la popup s'ouvre par-dessus la page, et on y travaille sans la quitter" do
    open_popup
    departure = current_path

    assert_selector "[data-testid=my-tasks-project-name]", text: @project.name
    assert_selector "[data-testid=my-tasks-sublist]", text: "Plantation"
    assert_selector "[data-testid=my-task]", count: 2
    screenshot_responsive("784-my-tasks-popup")

    # Cocher une to-do : elle quitte la liste, la popup reste ouverte.
    within("[data-testid=my-task]", match: :first) { find("[data-testid=my-task-complete]").click }
    assert_selector "[data-testid=my-task]", count: 1
    assert_selector "[data-testid=my-tasks-popup]", visible: true
    assert_equal departure, current_path, "la page de fond n'a pas bougé"

    # Basculer d'onglet : toujours dans la popup.
    find("[data-testid=my-tasks-tab-assigned]").click
    assert_selector "[data-testid=my-tasks-tab-assigned][aria-current=page]"
    assert_selector "[data-testid=my-tasks-popup]", visible: true
    assert_equal departure, current_path
  end

  test "les tâches terminées se déplient dans la popup" do
    finished = task("Déjà fait")
    finished.recordable.complete!(by: @user)

    open_popup
    find("[data-testid=my-tasks-show-completed]").click
    assert_selector "[data-testid=my-tasks-completed]"
    assert_text "Déjà fait"
    assert_selector "[data-testid=my-tasks-popup]", visible: true
    screenshot_responsive("784-my-tasks-popup-completed")

    find("[data-testid=my-tasks-hide-completed]").click
    assert_no_selector "[data-testid=my-tasks-completed]"
  end

  test "le ✕ ferme la popup, et Échap aussi" do
    open_popup
    find("[data-testid=my-tasks-popup-close]").click
    assert_no_selector "[data-testid=my-tasks-popup]", visible: true

    find("[data-testid=tray-toggle-tasks]").click
    assert_selector "[data-testid=my-tasks-popup]", visible: true
    find("body").send_keys(:escape)
    assert_no_selector "[data-testid=my-tasks-popup]", visible: true
  end

  # La popup ne doit pas déborder d'un écran de téléphone.
  test "la popup tient dans un écran de téléphone" do
    page.driver.browser.manage.window.resize_to(390, 844)
    open_popup
    overflow = page.evaluate_script(
      "document.documentElement.scrollWidth - document.documentElement.clientWidth"
    ).to_i
    assert overflow <= 0, "la popup déborde horizontalement de #{overflow}px à 390 px"
    assert_selector "[data-testid=my-tasks-popup-close]", visible: true
    screenshot_responsive("784-my-tasks-popup-mobile")
  ensure
    page.driver.browser.manage.window.resize_to(*DESKTOP)
  end
end
