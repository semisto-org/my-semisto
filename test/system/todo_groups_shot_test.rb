require "application_system_test_case"

# #649 — capture pour la PR : une liste avec ses tâches non groupées, deux
# GROUPES nommés portant chacun leurs tâches et leur propre ligne d'ajout, plus
# le menu d'en-tête ouvert sur « Ajouter un groupe ». Écran authentifié : Chrome
# headless ne sait pas se connecter seul, d'où le passage par Capybara.
class TodoGroupsShotTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Préparation du terrain")
    Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                       recordable: Todo.new, title: "Commander les plants")
    { "Montée" => [ "Décompacter la bande nord", "Cartographier les sources" ],
      "Descente" => [ "Poser le paillage" ] }.each_with_index do |(name, tasks), i|
      group = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                  recordable: TodoGroup.new, title: name, position: i)
      tasks.each { |t| Recording.compose!(bucket: @project, creator: @user, parent: group,
                                           recordable: Todo.new, title: t) }
    end
  end

  test "une liste avec ses groupes, et le menu qui les ajoute" do
    sign_in_as @user

    visit todoset_path(@todoset, ancienne: 1)
    # Les en-têtes de groupe se rendent en petites CAPITALES (CSS) : on lit le
    # titre, pas sa casse d'affichage.
    assert_selector "[data-testid=todo-group-title]", count: 2
    assert_text "MONTÉE"
    assert_text "DESCENTE"
    screenshot_fullpage("649-todo-groups")

    # Le grip vit à `opacity-0` jusqu'au survol (comme chez eux), et le clic est
    # posé en JS : en headless, un clic sur un grip de 16 px se perd (même cause
    # que `js_fill`/`js_submit`). L'événement reste un vrai clic — c'est bien
    # l'action Stimulus qui ouvre le panneau.
    find("h2", text: "Préparation du terrain").hover
    # #1350 — c'est `js_click` : même `find`, même `.click()` scripté, et le socle
    # y ajoute le garde de hit-testing (#1073) et la reprise (#1344).
    js_click "[data-testid=todolist-menu]"
    assert_selector "[data-testid=todolist-menu-add-group]"
    screenshot_responsive("649-todolist-menu")
  end
end
