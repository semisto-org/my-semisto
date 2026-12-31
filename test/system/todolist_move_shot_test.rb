require "application_system_test_case"

# #647 — capture jetable pour la PR : le menu d'en-tête de liste ouvert (avec
# « Déplacer ») et la carte de déplacement ouverte en place. Écran authentifié :
# Chrome headless ne sait pas se connecter seul, d'où le passage par Capybara.
class TodolistMoveShotTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Préparation du terrain")
    [ "Commander les plants", "Décompacter la bande nord", "Poser le paillage" ].each do |title|
      Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                         recordable: Todo.new, title: title)
    end
    other = Project.create!(hub: @hub, name: "Rucher", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)
    other.install_tool!(kind: "todoset", name: "To-dos", creator: @user)
  end

  test "le menu d'en-tête et la carte de déplacement d'une liste" do
    sign_in_as @user

    visit todoset_path(@todoset, ancienne: 1)
    assert_text "Préparation du terrain"
    # Le grip vit à `opacity-0` jusqu'au survol de l'en-tête (comme chez eux) :
    # sans le survol, Selenium ne le tient pas pour affiché.
    find("h2", text: "Préparation du terrain").hover
    # Clic déterministe : en headless, un clic sur un grip de 16 px se perd
    # (même cause que `js_fill`/`js_submit`). L'événement reste un vrai clic —
    # c'est bien l'action Stimulus qui ouvre le panneau.
    # #1350 — c'est `js_click` : même `find`, même `.click()` scripté, et le socle
    # y ajoute le garde de hit-testing (#1073) et la reprise (#1344).
    js_click "[data-testid=todolist-menu]"
    assert_selector "[data-testid=todolist-menu-move]"
    screenshot_responsive("647-todolist-menu")

    visit todoset_path(@todoset, deplacement_liste: @selected_list.id, ancienne: 1)
    assert_selector "[data-testid=todolist-move-form]"
    assert_text "Déplacer cette liste"
    screenshot_fullpage("647-todolist-move")
  end
end
