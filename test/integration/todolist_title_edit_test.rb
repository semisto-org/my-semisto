require "test_helper"

# Le NOM d'une liste s'édite depuis SA page, en cliquant (ou double-cliquant)
# dessus — comme le titre d'une tâche (`TodoTitleEditTest`). Demandé par
# Michael le 2026-10-09 : la page de liste montrait un `<h1>` inerte, et
# renommer obligeait à repasser par l'écran To-dos.
class TodolistTitleEditTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Annulation du cursus")
  end

  test "la page de liste offre un formulaire d'édition du nom, ouvert au clic sur le nom" do
    get todolist_path(@selected_list, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=todolist-title-edit] > summary [data-testid=todolist-title]", 1
    assert_select "[data-testid=todolist-title-form][action=?]", rename_todolist_path(@selected_list, retour: "todolist")
    assert_equal "Annulation du cursus", css_select("[data-testid=todolist-title-field]").first["value"]
  end

  test "renommer depuis la page de liste y ramène, avec le nouveau nom" do
    patch rename_todolist_path(@selected_list, retour: "todolist"), params: { todolist: { title: "Report du cursus" } }
    assert_redirected_to todolist_path(@selected_list)
    assert_equal "Report du cursus", @selected_list.reload.title
  end

  test "renommer depuis l'écran To-dos y ramène toujours" do
    patch rename_todolist_path(@selected_list), params: { todolist: { title: "Report du cursus" } }
    assert_redirected_to todoset_path(@todoset)
  end

  test "un nom VIDE ne détruit pas le nom existant" do
    patch rename_todolist_path(@selected_list, retour: "todolist"), params: { todolist: { title: "   " } }
    assert_equal "Annulation du cursus", @selected_list.reload.title
  end

  test "renommer ne touche pas à la description" do
    @selected_list.recordable.update!(description: "Notes de la liste")
    patch rename_todolist_path(@selected_list, retour: "todolist"), params: { todolist: { title: "Report du cursus" } }
    assert_equal "Notes de la liste", @selected_list.reload.recordable.description.to_plain_text
  end
end
