require "test_helper"

# 1149 (My Bar) — menu avatar « Mon compte » dans le footer du shell
# (parité Basecamp art. 1149) + raccourcis ⇧T/⇧B/⇧N listés dans l'aide.
class MyBarWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "le My Bar rend le menu avatar « Mon compte » et ses entrées" do
    get root_path(ancienne: 1)
    assert_response :success

    # Avatar + nom dans un <summary> (menu repliable), plus le titre « Mon compte ».
    assert_select "details summary", text: /#{Regexp.escape(@user.display_name)}/
    assert_select "details", text: /Mon compte/

    # Entrées du menu (libellés FR d'après le golden).
    assert_select "a", text: /Mon profil/
    assert_select "a", text: /Mon activité/
    assert_select "a", text: /Mes brouillons/
    assert_select "a", text: /Mes Boosts/
    assert_select "a[data-testid=my-bar-account][href=?]", account_path, text: /Compte et réglages/

    # Déconnexion = bouton DELETE /session dans le menu (plus de bouton « Quitter » autonome).
    assert_select "form[action=?] input[name=_method][value=delete]", session_path
  end

  test "l'aide des raccourcis liste ⇧T / ⇧B / ⇧N" do
    get root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=kbd-help]" do
      assert_select "kbd", text: "T"
      assert_select "kbd", text: "B"
      assert_select "kbd", text: "N"
    end
  end
end
