require "application_system_test_case"

# Refonte, étape 8 (Michael, 2026-10-18 : « activer la nouvelle interface par
# défaut et la rendre utilisable sur mobile ») — sur téléphone, la barre du
# cadre devient un tiroir. Ce qui ne se prouve qu'au navigateur : le bouton
# l'ouvre, Échap le ferme, et une entrée mène à son écran.
class CadreTiroirSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:two)
    @user.update!(superadmin: false)
    Membership.find_or_create_by!(user: @user, hub: hubs(:wallonie)) { |m| m.role = "member" }
  end

  test "sur téléphone, le menu ouvre la navigation du cadre et mène à une entrée" do
    sign_in_as @user
    en_mobile do
      visit root_path(ancienne: 1)
      assert_no_selector "[data-testid=cadre]"
      assert_no_selector "[data-testid=cadre-tiroir]"

      find("[data-testid=cadre-tiroir-ouvrir]").click
      within("[data-testid=cadre-tiroir]") do
        assert_selector "[data-testid=cadre-accueil][href='/']"
        find("[data-testid=cadre-agenda]").click
      end
      assert_current_path "/app/agenda"

      # L'Agenda est un écran React, qui n'a pas ce tiroir : le reste du banc (le tiroir se referme à l'arrivée,
      # se rouvre, Échap le referme) prouve le comportement partagé du cadre sur une page v1 servie.
      visit root_path(ancienne: 1)
      assert_no_selector "[data-testid=cadre-tiroir]"

      find("[data-testid=cadre-tiroir-ouvrir]").click
      assert_selector "[data-testid=cadre-tiroir]"
      find("body").send_keys(:escape)
      assert_no_selector "[data-testid=cadre-tiroir]"
      assert_equal "false", find("[data-testid=cadre-tiroir-ouvrir]")["aria-expanded"]
    end
  end

  test "sur grand écran, la barre est là et le bouton menu ne l'est pas" do
    sign_in_as @user
    visit root_path(ancienne: 1)
    assert_selector "[data-testid=cadre]"
    assert_no_selector "[data-testid=cadre-tiroir-ouvrir]"
  end
end
