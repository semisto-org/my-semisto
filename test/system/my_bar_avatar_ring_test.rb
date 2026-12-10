require "application_system_test_case"

# L'avatar de la My Bar portait `ring-2 ring-white/25` sur la boîte EXTÉRIEURE
# du partial `shared/avatar` — une boîte carrée, seule l'image dedans est ronde.
# Le liseré dessinait donc un encadré carré autour du cercle. Le liseré vit
# désormais sur une boîte arrondie, en blanc plein, 2 px.
class MyBarAvatarRingTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.avatar.attach(io: file_fixture("avatar.png").open, filename: "avatar.png", content_type: "image/png")
    sign_in_as @user
  end

  test "le liseré blanc de l'avatar suit le cercle, sans encadré carré" do
    page.driver.browser.manage.window.resize_to(*DESKTOP)
    visit root_path(ancienne: 1)
    style = sur_le_noeud_vivant!("lire le style de l'avatar") do
      boite = find("[data-testid=my-bar-moi] > span[title]", match: :first)
      page.evaluate_script(<<~JS, boite)
        ((n) => {
          const s = getComputedStyle(n)
          return { radius: s.borderTopLeftRadius, shadow: s.boxShadow }
        })(arguments[0])
      JS
    end
    assert_not_equal "0px", style["radius"], "la boîte qui porte le liseré doit être arrondie"
    assert_includes style["shadow"], "rgb(255, 255, 255) 0px 0px 0px 2px", "liseré blanc plein de 2 px attendu"
    screenshot_responsive("my-bar-avatar")
  end
end
