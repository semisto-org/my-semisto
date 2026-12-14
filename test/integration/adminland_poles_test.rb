require "test_helper"

class AdminlandPolesTest < ActionDispatch::IntegrationTest
  setup do
    sign_in_as users(:one) # admin of Wallonie
    post switch_hub_path(hubs(:wallonie))
  end

  test "opening pôles on the React screen's API seeds the canonical defaults" do
    assert_difference -> { hubs(:wallonie).poles.count }, 4 do
      get "/api/v1/my/hub/reglages/poles"
    end
    assert_response :success
    libelles = JSON.parse(response.body).dig("hub_reglages_poles", "poles").map { |p| p["libelle"] }
    assert_includes libelles, "Design Lab"
    assert_includes libelles, "Pépinière-école"
  end

  test "the v1 pôles page leads to the React screen" do
    get hub_settings_poles_path
    assert_redirected_to "/app/hub/reglages/poles"
  end

  test "rename a pôle and assign a project to it" do
    hubs(:wallonie).ensure_default_poles!
    pole = hubs(:wallonie).poles.find_by(canonical_key: "nursery")

    patch hub_settings_pole_path(pole), params: { pole: { label: "Pépinière des 4 Sources" } }
    assert_equal "Pépinière des 4 Sources", pole.reload.label

    project = Project.create!(hub: hubs(:wallonie), name: "Multiplication", kind: "design", creator: users(:one))
    project.project_memberships.create!(user: users(:one))
    patch project_path(project), params: { project: { pole_id: pole.id } }
    assert_equal pole.id, project.reload.pole_id
  end
end
