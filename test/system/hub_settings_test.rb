require "application_system_test_case"

# ISC-205 — captures des Paramètres du hub (dashboard + Personnes et rôles avec la
# gestion des grants d'interface) pour la PR.
class HubSettingsSystemTest < ApplicationSystemTestCase
  setup { @user = users(:one) } # admin

  test "hub settings dashboard and people/grants render; screenshots" do
    sign_in_as @user
    visit hub_settings_root_path
    assert_selector "body"
    screenshot_fullpage("hub-settings-dashboard")

    visit hub_settings_people_path
    assert_selector "body"
    screenshot_fullpage("hub-settings-people-grants")
  end
end
