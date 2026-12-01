require "test_helper"

class ProjectMembershipsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @two = users(:two)
    @hub = hubs(:wallonie) # both members of the hub
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "add and remove a project member, and toggle access" do
    assert_difference -> { @project.members.count }, 1 do
      post project_project_memberships_path(@project), params: { user_id: @two.id }
    end
    assert_includes @project.reload.members, @two

    assert_difference -> { @project.members.count }, -1 do
      delete project_project_membership_path(@project, @two)
    end

    patch project_path(@project), params: { project: { access: "all_access" } }
    assert_equal "all_access", @project.reload.access
  end
end
