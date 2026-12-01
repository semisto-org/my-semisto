require "test_helper"

class AdminlandPolesTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:one) # admin of Wallonie
    post switch_hub_path(hubs(:wallonie))
  end

  test "opening pôles seeds the canonical defaults" do
    assert_difference -> { hubs(:wallonie).poles.count }, 4 do
      get hub_settings_poles_path
    end
    assert_response :success
    assert_match "Design Lab", response.body
    assert_match "Pépinière-école", response.body
  end

  test "rename a pôle and assign a project to it" do
    get hub_settings_poles_path # seed
    pole = hubs(:wallonie).poles.find_by(canonical_key: "nursery")

    patch hub_settings_pole_path(pole), params: { pole: { label: "Pépinière des 4 Sources" } }
    assert_equal "Pépinière des 4 Sources", pole.reload.label

    project = Project.create!(hub: hubs(:wallonie), name: "Multiplication", kind: "design", creator: users(:one))
    project.project_memberships.create!(user: users(:one))
    patch project_path(project), params: { project: { pole_id: pole.id } }
    assert_equal pole.id, project.reload.pole_id
  end
end
