require "test_helper"

class PlanWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @plan = @project.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording
  end

  test "place a plant marker on the plan" do
    assert_difference -> { PlantMarker.count }, 1 do
      post concept_plant_markers_path(@plan),
           params: { plant_marker: { species_name: "Malus domestica", number: "1", x: "0.42", y: "0.61", diameter_cm: "300" } }
    end
    # Epic #1014 — le marqueur se DESSINE dans l'éditeur, plus sur la page de
    # l'outil : on vérifie ce qui a été écrit, pas un rendu qui a déménagé.
    assert_redirected_to concept_path(@plan)
    marker = Recording.where(recordable_type: "PlantMarker").order(:created_at).last.recordable
    assert_equal 0.42, marker.x.to_f
    assert_equal 0.61, marker.y.to_f
  end
end
