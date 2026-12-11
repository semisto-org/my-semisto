require "application_system_test_case"

# #875 — les deux tableaux de bord après le partage. Sert aussi à produire les
# captures jointes à la PR.
class AdminlandMultihubSplitSystemTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @hub = @admin.memberships.order(:created_at, :id).first.hub
    @admin.memberships.where.not(hub_id: @hub.id).delete_all
    Membership.find_or_create_by!(user: @admin, hub: @hub).update!(role: "admin")
    @admin.update!(full_name: "Michael Brasseur")
  end

  test "Adminland (React) ne montre plus que le réseau ; les Paramètres du hub portent le reste" do
    sign_in_as @admin

    visit adminland_root_path
    assert_current_path "/app/hub/settings/adminland", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=adminland-nova-usage-link]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=adminland-people-merge-link]"
    assert_no_selector "[data-testid=adminland-trash-link]"
    screenshot_fullpage("875-adminland-reseau")

    visit hub_settings_root_path(ancienne: 1)
    assert_selector "[data-testid=hub-settings-trash-link]"
    assert_selector "[data-testid=hub-settings-projects-link]"
    assert_selector "[data-testid=hub-settings-groups-link]"
    screenshot_fullpage("875-parametres-du-hub")
  end
end
