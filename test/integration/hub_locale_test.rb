require "test_helper"

# 4.4 (dernier reste nommé) — la langue par défaut du hub s'édite dans les
# paramètres du hub. C'est la locale que voit un membre SANS préférence
# personnelle (cascade user → hub → fr, ApplicationController#switch_locale —
# la cascade existait, l'édition manquait).
class HubLocaleTest < ActionDispatch::IntegrationTest
  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  test "an admin changes the hub default locale and a new invitee inherits it" do
    patch hub_settings_locale_path, params: { hub: { default_locale: "en" } }
    assert_redirected_to hub_settings_root_path
    assert_equal "en", @hub.reload.default_locale

    # La locale user étant TOUJOURS posée (validation), le default_locale du
    # hub agit à la NAISSANCE : un invité d'un hub anglophone naît en anglais
    # (il changera dans /account). C'est le câblage qui manquait — l'invitation
    # posait le défaut DB « fr » quel que soit le hub.
    post hub_settings_people_path, params: { user: { email_address: "newcomer@example.com", name: "New Comer" }, role: "member" }
    assert_equal "en", User.find_by(email_address: "newcomer@example.com").locale
  end

  test "a forged locale is refused" do
    patch hub_settings_locale_path, params: { hub: { default_locale: "xx" } }
    assert_redirected_to hub_settings_root_path
    assert_equal "fr", @hub.reload.default_locale
  end

  test "a plain member cannot change the hub locale" do
    membre = User.create!(email_address: "membre-locale@example.com", password: "password", kind: "human")
    Membership.create!(user: membre, hub: @hub, role: "member")
    sign_in_as membre
    post switch_hub_path(@hub)
    patch hub_settings_locale_path, params: { hub: { default_locale: "en" } }
    assert_response :redirect
    assert_equal "fr", @hub.reload.default_locale
  end

  test "the dashboard shows the locale card with the current value selected" do
    get hub_settings_root_path(ancienne: 1)
    assert_select "[data-testid=hub-locale-card]" do
      assert_select "select[name='hub[default_locale]'] option[selected][value=fr]"
    end
  end
end
