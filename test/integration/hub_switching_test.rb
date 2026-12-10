require "test_helper"

class HubSwitchingTest < ActionDispatch::IntegrationTest
  test "a member of two hubs can switch between them" do
    sign_in_as users(:one)

    post switch_hub_path(hubs(:catalunya))
    assert_redirected_to root_path
    get root_path(ancienne: 1) # la racine mène à l'écran React : l'indicateur de hub se lit sur la page v1
    assert_select "[data-hub]", text: "Semisto Catalunya"

    post switch_hub_path(hubs(:wallonie))
    assert_redirected_to root_path
    get root_path(ancienne: 1) # la racine mène à l'écran React : l'indicateur de hub se lit sur la page v1
    assert_select "[data-hub]", text: "Semisto Wallonie"
  end

  test "cannot switch to a hub you do not belong to (isolation)" do
    sign_in_as users(:two) # member of Wallonie only

    post switch_hub_path(hubs(:catalunya))
    assert_redirected_to root_path
    get root_path(ancienne: 1) # la racine mène à l'écran React : l'indicateur de hub se lit sur la page v1
    assert_select "[data-hub]", text: "Semisto Wallonie"
  end
end
