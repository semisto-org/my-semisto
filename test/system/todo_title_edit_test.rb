require "application_system_test_case"

# Le geste RÉEL : cliquer le titre d'une tâche sur sa page, le corriger, le voir
# changer. C'est le seul test qui prouve la promesse de Michael — « on peut
# l'éditer en cliquant dessus » — parce que la bascule titre → champ se joue en
# CSS (`[&[open]>summary]:hidden`) et qu'aucune assertion de HTML ne peut voir
# si le titre a vraiment cédé la place.
class TodoTitleEditTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Semis")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                               recordable: Todo.new, title: "Trier les graines")
    sign_in_as @user
  end

  test "cliquer le titre l'ouvre en édition, et le champ REMPLACE le titre" do
    visit todo_path(@todo, ancienne: 1)
    assert_selector "[data-testid=todo-title]", text: "Trier les graines"
    assert_no_selector "[data-testid=todo-title-field]", visible: true

    find("[data-testid=todo-title]").click

    assert_selector "[data-testid=todo-title-field]", visible: true
    # LA vérification qui compte : le titre a cédé la place, il ne s'est pas
    # ajouté un formulaire dessous. C'est ça, « éditer en cliquant dessus ».
    assert_no_selector "[data-testid=todo-title]", visible: true
  end

  test "corriger le titre et enregistrer : la page le porte, la base aussi" do
    visit todo_path(@todo, ancienne: 1)
    find("[data-testid=todo-title]").click

    field = find("[data-testid=todo-title-field]")
    field.fill_in with: "Trier les graines de courges"
    find("[data-testid=todo-title-submit]").click

    assert_selector "[data-testid=todo-title]", text: "Trier les graines de courges"
    assert_eventually("Trier les graines de courges") { @todo.reload.title }
  end

  test "Annuler referme sans rien changer" do
    visit todo_path(@todo, ancienne: 1)
    find("[data-testid=todo-title]").click
    find("[data-testid=todo-title-field]").fill_in with: "Un titre qu'on ne garde pas"

    find("[data-testid=todo-title-cancel]").click

    assert_selector "[data-testid=todo-title]", text: "Trier les graines"
    assert_equal "Trier les graines", @todo.reload.title
  end
end
