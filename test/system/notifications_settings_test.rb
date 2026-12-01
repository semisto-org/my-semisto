require "application_system_test_case"

# #137 — vérif UI de la page Réglages de notifications : la bannière de statut, le
# radio « Quand ? » et l'affichage conditionnel des heures calmes (Stimulus).
class NotificationsSettingsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(quiet_hours_enabled: false) # part en mode 24/7
  end

  test "24/7 hides the quiet-hours detail; work-hours reveals it; screenshots" do
    sign_in_as @user
    visit notifications_account_path

    assert_text I18n.t("account.notifications.status.enabled")

    # 24/7 sélectionné (défaut) → détails masqués : capture de la page restructurée
    # (bannière + Rappels sous Quoi + radio) pour la PR.
    assert_not find("[data-testid=notif-quiet-details]", visible: :all).visible?
    screenshot_fullpage("notifications-settings")

    # Choisir « heures de travail » → les détails apparaissent (Stimulus).
    find("[data-testid=notif-quiet-mode-work_hours]").click
    assert find("[data-testid=notif-quiet-details]").visible?

    # Revenir en 24/7 → masqué de nouveau.
    find("[data-testid=notif-quiet-mode-always]").click
    assert_not find("[data-testid=notif-quiet-details]", visible: :all).visible?
  end
end
