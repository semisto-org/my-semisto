require "application_system_test_case"

# Vérification UI (Capybara/Selenium, desktop + mobile) de l'écran « Personnes &
# rôles » des Paramètres du hub, avec les ajouts de la mission de nuit :
#   1) l'email DE CONNEXION (users.email_address) rendu par personne,
#   2) la présence « Vu en ligne : … » (temps relatif FR, ou « jamais »),
#   3) un accès attribuable dans « Accès aux interfaces » (Finances).
# Capture un screenshot desktop + mobile pour la PR.
class HubSettingsPeopleTest < ApplicationSystemTestCase
  setup do
    @admin  = users(:one) # admin de Wallonie
    @member = users(:two) # membre de Wallonie
    @hub    = hubs(:wallonie)
    # Pas de session hub en test système : le hub courant se résout au premier
    # membership. On retire les autres memberships de l'admin pour garantir Wallonie.
    @admin.memberships.where.not(hub_id: @hub.id).delete_all

    @admin.update_column(:last_seen_at, 3.days.ago) # présence connue → temps relatif
    @member.update_column(:last_seen_at, nil)        # jamais vu en ligne
    # Un grant Finances déjà accordé à l'admin → pastille verte « Finances ✓ » visible.
    InterfaceGrant.create!(user: @admin, interface: "financio", hub: @hub, granted_by: @admin)
  end

  test "l'écran Personnes et rôles rend email de connexion, présence et accès aux interfaces" do
    sign_in_as @admin
    visit hub_settings_people_path

    assert_selector "h1", text: "Personnes et rôles"

    # 1) Email de connexion (users.email_address) affiché par personne.
    assert_selector "[data-testid=person-login-email]", text: /#{Regexp.escape(@admin.email_address)}/

    # 2) Présence « Vu en ligne » : temps relatif pour l'admin, « jamais » ailleurs.
    assert_selector "[data-testid=person-last-seen]", text: /Vu en ligne : il y a/
    assert_selector "[data-testid=person-last-seen]", text: /Vu en ligne : jamais/

    # 3) Accès Finances attribuable + pastille accordée (verte, ✓) pour l'admin ;
    #    les interfaces retirées le 2026-10-27 n'apparaissent plus.
    assert_selector "[data-testid=grant-financio][data-granted=true]"
    assert_no_selector "[data-testid=grant-nurserio]"
    assert_no_selector "[data-testid=grant-builder]"

    screenshot_responsive "hub-personnes-roles"
  end
end
