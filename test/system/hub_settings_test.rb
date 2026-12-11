require "application_system_test_case"

# ISC-205 : capture du tableau de bord des Paramètres du hub pour la PR. « Personnes et rôles » est
# l'écran React : voir hub_invitations_test.rb (navigateur) et Personnes.test.tsx (vitest).
class HubSettingsSystemTest < ApplicationSystemTestCase
  setup { @user = users(:one) } # admin

  test "hub settings dashboard renders; screenshot" do
    sign_in_as @user
    visit hub_settings_root_path(ancienne: 1)
    assert_selector "body"
    screenshot_fullpage("hub-settings-dashboard")
  end
end
