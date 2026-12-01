require "test_helper"

class HubSwitchingTest < ActionDispatch::IntegrationTest
  test "a member of two hubs can switch between them" do
    sign_in_as users(:one)

    post switch_hub_path(hubs(:catalunya))
    follow_redirect!
    assert_select "[data-hub]", text: "Semisto Catalunya"

    post switch_hub_path(hubs(:wallonie))
    follow_redirect!
    assert_select "[data-hub]", text: "Semisto Wallonie"
  end

  test "cannot switch to a hub you do not belong to (isolation)" do
    sign_in_as users(:two) # member of Wallonie only

    post switch_hub_path(hubs(:catalunya))
    follow_redirect!
    assert_select "[data-hub]", text: "Semisto Wallonie"
  end
end
