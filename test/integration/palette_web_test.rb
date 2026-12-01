require "test_helper"

class PaletteWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Jardin-forêt Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @palette = @project.install_tool!(kind: "palette", name: "Palette végétale", creator: @user).root_recording
  end

  test "add a plant to the palette by strata" do
    assert_difference -> { PaletteItem.count }, 1 do
      post palette_palette_items_path(@palette),
           params: { palette_item: { name: "Sambucus nigra", common_name: "Sureau noir", strata: "shrub", quantity: "3", unit_price_euros: "12" } }
    end
    follow_redirect!
    assert_match "Sambucus nigra", response.body
    assert_match "Arbustive", response.body # libellé canonique du prototype (T3)
  end
end
