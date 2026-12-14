require "test_helper"

class ExternalLinkWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "add an external link tool to a project" do
    assert_difference -> { Tool.where(kind: "external_link").count }, 1 do
      post project_tools_path(@project), params: { kind: "external_link", name: "Loomio", url: "https://loomio.org" }
    end
    follow_redirect!
    get edit_project_path(@project, ancienne: 1)
    assert_match "Loomio", response.body
  end
end
