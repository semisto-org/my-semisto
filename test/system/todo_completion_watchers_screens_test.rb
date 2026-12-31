require "application_system_test_case"

# #600 — captures de la rangée « Quand c'est fait » aux DEUX écrans (formulaire
# de création dans la liste, et page tâche), desktop + mobile.
class TodoCompletionWatchersScreensTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @colleague = users(:two)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    [ @user, @colleague ].each { |u| @project.project_memberships.create!(user: u) }
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                                recordable: Todolist.new, title: "Sprint")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                               recordable: Todo.new, title: "Réparer la clôture du verger")
    @todo.recordable.completion_watcher_ids = [ @colleague.id ]
  end

  test "le formulaire de création porte la rangée « Quand c'est fait »" do
    sign_in_as @user
    visit todoset_path(@set, nouvelle_tache: @selected_list.id, ancienne: 1)
    assert_selector "[data-testid=todo-add-form] [data-testid=todo-add-watchers]"
    assert_text I18n.t("ui.quand_c_est_fait")
    screenshot_fullpage("600-formulaire-creation")
  end

  test "la page tâche porte la rangée « Quand c'est fait »" do
    sign_in_as @user
    visit todo_path(@todo, ancienne: 1)
    assert_selector "[data-testid=todo-watchers-row]"
    assert_text @colleague.display_name
    screenshot_fullpage("600-page-tache")
  end
end
