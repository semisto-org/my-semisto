require "test_helper"

# « Assigné à » montrait des initiales même pour qui a une photo de profil
# (Michael, 2026-10-09). Le sélecteur de personnes (`shared/_people_field`)
# porte maintenant la photo dans son catalogue — d'où le contrôleur la pose
# sur les suggestions et les jetons — et sur les jetons rendus par le serveur.
class PeopleFieldAvatarsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other_one)
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                                recordable: Todolist.new, title: "Sprint")
    @user.avatar.attach(fixture_file_upload("avatar.png", "image/png"))
  end

  test "le catalogue du champ « Assigné à » porte la photo de qui en a une" do
    get todoset_path(@set, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=todo-add-assignee-field] template" do |template|
      catalogue = Nokogiri::HTML.fragment(template.first.inner_html)
      with = catalogue.at_css("[data-id='#{@user.id}']")
      without = catalogue.at_css("[data-id='#{@other_one.id}']")
      assert_match %r{/rails/active_storage/}, with["data-avatar"]
      assert_equal "", without["data-avatar"].to_s
      # Les initiales de la pastille de secours viennent du nom COMPLET.
      assert_equal initiales(@user), with["data-initial"]
    end
  end

  test "un jeton déjà posé montre la photo par-dessus ses initiales" do
    todo = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                              recordable: Todo.new, title: "Tailler")
    todo.recordable.assignees << @user
    get todo_path(todo, ancienne: 1)
    assert_response :success

    assert_select "[data-token] img[src*='/rails/active_storage/']"
  end

  private

  def initiales(user)
    ApplicationController.helpers.initials_for(user.full_name)
  end
end
