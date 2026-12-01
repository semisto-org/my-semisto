require "test_helper"

class ToolsReorderWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)        # admin + member of the project, in Wallonie
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)

    @project = Project.create!(hub: @hub, name: "Cercle Outils", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)

    @board = @project.install_tool!(kind: "message_board", creator: @user) # position 1 after Nova-free defaults
    @todos = @project.install_tool!(kind: "todoset", creator: @user)
    @docs  = @project.install_tool!(kind: "vault", creator: @user)
  end

  test "reorder persists column and position for each tool" do
    patch reorder_project_tools_path(@project), params: {
      order: [
        { id: @docs.id,  column: 0, position: 0 },
        { id: @board.id, column: 1, position: 0 },
        { id: @todos.id, column: 1, position: 1 }
      ]
    }
    assert_response :no_content

    assert_equal [ 0, 0 ], [ @docs.reload.column, @docs.position ]
    assert_equal [ 1, 0 ], [ @board.reload.column, @board.position ]
    assert_equal [ 1, 1 ], [ @todos.reload.column, @todos.position ]
  end

  test "reorder is isolated per hub (cross-hub project is not found)" do
    other_hub = hubs(:catalunya)
    other_project = Project.create!(hub: other_hub, name: "Altre", kind: "circle", creator: @user)
    other_tool = other_project.install_tool!(kind: "message_board", creator: @user)

    # Signed into Wallonie, the Catalunya project must be invisible.
    patch reorder_project_tools_path(other_project), params: {
      order: [ { id: other_tool.id, column: 3, position: 3 } ]
    }
    assert_response :not_found
    assert_equal [ 0, other_tool.position ], [ other_tool.reload.column, other_tool.position ]
  end

  test "a hub member who is not a project member cannot reorder" do
    sign_out
    non_member = users(:two) # member of Wallonie, NOT a member of @project
    sign_in_as non_member
    post switch_hub_path(@hub)

    patch reorder_project_tools_path(@project), params: {
      order: [ { id: @board.id, column: 2, position: 2 } ]
    }
    assert_response :forbidden
    assert_equal [ 0, @board.position ], [ @board.reload.column, @board.position ]
  end

  test "forged tool id belonging to another project is ignored" do
    other_project = Project.create!(hub: @hub, name: "Voisin", kind: "circle", creator: @user)
    other_project.project_memberships.find_or_create_by!(user: @user)
    foreign_tool = other_project.install_tool!(kind: "vault", creator: @user)

    patch reorder_project_tools_path(@project), params: {
      order: [ { id: foreign_tool.id, column: 5, position: 5 } ]
    }
    assert_response :no_content

    # The foreign tool keeps its original layout — it isn't a @project tool.
    assert_equal [ 0, foreign_tool.position ], [ foreign_tool.reload.column, foreign_tool.position ]
  end
end
