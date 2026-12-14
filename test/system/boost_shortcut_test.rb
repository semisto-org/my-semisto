require "application_system_test_case"

# Boosts #12 (ISC-189, art. 1131) — raccourci clavier Shift+O → « Vous avez des
# Boosts ! ». Complète les raccourcis globaux (keyboard_controller).
class BoostShortcutTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
  end

  test "Shift+O navigue vers la page Boosts, et l'aide le liste" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    # L'aide clavier (?) documente le raccourci (overlay masqué au repos).
    assert_selector "[data-testid=kbd-help]", text: "Mes Boosts", visible: :all

    # Shift+O → /boosts.
    find("body").send_keys([ :shift, "o" ])
    assert_current_path "/app/boosts", wait: ATTENTE_SERVEUR
  end
end
