require "test_helper"

# Le TITRE d'une tâche s'édite depuis SA page, en cliquant dessus — « Click a
# to-do or list title to edit inline » (Reference/Basecamp §2.3). Signalé par
# Michael le 2026-08-28 : c'était le SEUL champ orphelin de l'écran. Les notes,
# les dates, les assignations, les guetteurs et la récurrence portaient chacun
# leur formulaire ; le titre était un `<h1>` inerte.
#
# Le serveur savait déjà faire — `TodosController#update` accepte `todo[title]`
# depuis longtemps. C'est la porte d'entrée qui manquait, et c'est elle qu'on
# épingle ici, en plus du geste complet.
class TodoTitleEditTest < ActionDispatch::IntegrationTest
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
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                               recordable: Todo.new, title: "Appeler Diane")
  end

  test "la page offre un formulaire d'édition du titre, ouvert au clic sur le titre" do
    get todo_path(@todo, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=todo-title-edit] > summary [data-testid=todo-title]", 1,
      "le titre doit être le déclencheur : c'est le geste demandé, cliquer DESSUS"
    assert_select "[data-testid=todo-title-form] [data-testid=todo-title-field]", 1
    assert_equal @todo.title, css_select("[data-testid=todo-title-field]").first["value"]
  end

  test "sans JavaScript, le formulaire est DÉJÀ dans la page — il n'est pas chargé au clic" do
    # C'est la raison d'être du `<details>` : le geste survit à l'absence de JS.
    # Un contrôleur Stimulus qui irait chercher le formulaire au clic laisserait
    # un titre inerte le jour où le JS ne se charge pas.
    get todo_path(@todo, ancienne: 1)
    assert_select "[data-testid=todo-title-form][action=?]", todo_path(@todo)
  end

  test "enregistrer un nouveau titre le change vraiment" do
    patch todo_path(@todo), params: { todo: { title: "Appeler Diane avant vendredi" } }
    assert_redirected_to todo_path(@todo)
    assert_equal "Appeler Diane avant vendredi", @todo.reload.title
  end

  test "un titre VIDE ne détruit pas le titre existant" do
    # Le garde vit dans le contrôleur (`if p[:title].present?`). Sans lui, une
    # soumission accidentelle laisserait une tâche sans nom, impossible à
    # retrouver dans sa liste.
    patch todo_path(@todo), params: { todo: { title: "   " } }
    assert_equal "Appeler Diane", @todo.reload.title
  end

  test "éditer le titre n'achève pas la tâche" do
    # Le formulaire du titre ne porte PAS la case `completed`. La règle du
    # contrôleur — « sans la clé, rien ne bouge » — doit donc tenir ici.
    patch todo_path(@todo), params: { todo: { title: "Appeler Diane lundi" } }
    assert_not @todo.reload.recordable.completed?, "un renommage n'est pas un achèvement"
  end
end
