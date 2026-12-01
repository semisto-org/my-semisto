require "application_system_test_case"

# ISC-237/238 — captures de l'interface superadmin /network (dashboard réseau +
# stats agrégées + création de hub) pour la PR. Prouve aussi le fix du wart :
# /network atterrit DIRECTEMENT sur la liste des hubs (plus de squelette
# « Bientôt disponible »).
class NetworkSuperadminSystemTest < ApplicationSystemTestCase
  setup { @user = users(:one).tap { |u| u.update!(superadmin: true) } }

  test "network root lands on the hubs list (no skeleton); dashboard + form screenshots" do
    sign_in_as @user

    # Wart fix : /network redirige vers la liste des hubs, pas un squelette.
    visit network_root_path
    assert_current_path network_hubs_path
    assert_selector "[data-testid=network-hubs]"
    assert_selector "[data-testid=hub-row]", minimum: 1
    assert_no_text "Bientôt disponible"
    screenshot_fullpage("network-dashboard") # -> desktop + mobile

    visit new_network_hub_path
    assert_selector "body"
    screenshot_fullpage("network-hub-provisioning-form") # -> desktop + mobile
  end
end
