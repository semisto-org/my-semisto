require "test_helper"

# ISC-143 — the Hilltop View report: a cross-project grid of mini hill charts,
# windowed to the last 90 days.
class HilltopViewTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @set, recordable: Todolist.new, title: "Conception")
  end

  test "the reports page shows the Hilltop View section and its subtitle" do
    get reports_path(ancienne: 1)
    assert_response :success
    assert_match "Hilltop View", response.body
    assert_match "Voyez où en sont vos Hill Charts", response.body
  end

  test "a project with a recent hill update appears in the Hilltop grid" do
    @list.recordable.update!(tracked_on_hill: true, hill_position: 40, hill_color: "#15803d")
    Recording.compose!(bucket: @project, creator: @user, parent: @set, recordable: HillChartSnapshot.new(positions: { @list.id.to_s => 40 }))

    get reports_path(ancienne: 1)
    assert_match "data-testid=\"hilltop-view\"", response.body
    assert_match "Tous les Hill Charts mis à jour ces 90 derniers jours", response.body
    assert_match "Jardin Dupont", response.body
  end

  test "a project whose last hill update is older than 90 days is excluded" do
    @list.recordable.update!(tracked_on_hill: true, hill_position: 40, hill_color: "#15803d")
    snapshot = Recording.compose!(bucket: @project, creator: @user, parent: @set, recordable: HillChartSnapshot.new(positions: { @list.id.to_s => 40 }))
    snapshot.update_column(:created_at, 100.days.ago)

    get reports_path(ancienne: 1)
    # The section header is always present, but no Hilltop card for this project.
    assert_match "Hilltop View", response.body
    assert_no_match "data-testid=\"hilltop-card\"", response.body
  end
end
