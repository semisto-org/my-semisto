require "application_system_test_case"

# 2026-10-28 (Michael) — « Panneau de recherche : doit se fermer au clic
# ailleurs sur la page ou <Esc> ». Le panneau se fermait bien quand il venait
# d'être ouvert ; il revenait OUVERT après un retour arrière (Turbo l'avait
# photographié ouvert), sans les écoutes qui le referment.
class CadreRechercheTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @user, hub: @hub) { |m| m.role = "member" }
  end

  def panneau = "[data-testid=cadre] [data-testid=jump-menu-panel]"

  test "le panneau de recherche se ferme au clic ailleurs et à Échap, même après un retour arrière" do
    sign_in_as @user
    visit activity_feed_path

    find("[data-testid=cadre-recherche]").click
    assert_selector panneau
    cliquer_sur_le_voile
    assert_no_selector panneau

    find("[data-testid=cadre-recherche]").click
    assert_selector panneau
    find("body").send_keys(:escape)
    assert_no_selector panneau

    find("[data-testid=cadre-recherche]").click
    within(panneau) { first("a[href]").click }
    assert_no_current_path activity_feed_path
    go_back
    assert_current_path activity_feed_path
    assert_no_selector panneau
  end

  # 2026-10-28 (Michael) — « Quand on affiche le panneau de recherche, la page
  # doit avoir un effet blur/glass afin que l'utilisateur se concentre sur la
  # recherche. » Le panneau monte dans la couche supérieure (dialog modal) : son
  # voile floute toute la page, barre du cadre et My Bar comprises.
  test "la page se floute derrière le panneau de recherche" do
    sign_in_as @user
    visit activity_feed_path

    find("[data-testid=cadre-recherche]").click
    assert_selector panneau
    assert_equal true, evaluate_script(%(document.querySelector("#{panneau}").open))
    voile = evaluate_script(<<~JS)
      (() => {
        const s = getComputedStyle(document.querySelector("#{panneau}"), "::backdrop")
        return s.backdropFilter || s.webkitBackdropFilter
      })()
    JS
    assert_includes voile, "blur("

    # Au-dessus de tout : au coin bas-gauche (barre du cadre, My Bar), le
    # pointeur ne touche plus la page — il tombe sur le voile, dont la cible
    # est le dialog lui-même.
    assert_equal true, evaluate_script(<<~JS)
      (() => {
        const el = document.elementFromPoint(5, window.innerHeight - 5)
        return el === document.querySelector("#{panneau}")
      })()
    JS

    cliquer_sur_le_voile
    assert_no_selector panneau
    assert_equal false, evaluate_script(%(document.querySelector("#{panneau}").open))
  end

  private

  # Un clic sur la page, hors du panneau : il tombe sur le voile.
  def cliquer_sur_le_voile
    page.driver.browser.action.move_to_location(300, 400).click.perform
  end
end
