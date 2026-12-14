require "application_system_test_case"

# Phase 9.1 (ISC-261/262) — portail My Semisto : écran de connexion (lien magique)
# et shell membre (sidebar 5 entrées dont « Mes Semos (bientôt) » désactivée,
# header mobile). Capture desktop + mobile pour la PR.
class MySemistoShellTest < ApplicationSystemTestCase
  include PortailEnBancSysteme
  setup do
    @member = Member.create!(email: "marie.portail@example.com", name: "Marie Dupont", locale: "fr")
    @member.member_enrollments.create!(hub: hubs(:wallonie)) # gate ASBL #355 (#696)
  end

  # Captures déterministes : fige les animations (fade-up/blobs) à leur état final
  # avant screenshot — sinon la bannière est capturée en plein fondu.
  def freeze_animations
    page.execute_script(<<~JS)
      const style = document.createElement("style");
      style.innerHTML = "*, *::before, *::after { animation: none !important; transition: none !important; }";
      document.head.appendChild(style);
    JS
  end

  test "login screen shows the magic-link form with the portal identity" do
    visit my_semisto_login_path

    assert_text I18n.t("my_semisto.auth.subtitle")
    assert_selector "input[type=email][required]"
    assert_button I18n.t("my_semisto.auth.submit")
    assert_text I18n.t("my_semisto.auth.tagline")

    freeze_animations
    screenshot_responsive "my-semisto-login"
  end

  test "a member lands on the shell after following a magic link" do
    token = MySemisto::Token.login_link(@member)
    visit my_semisto_verify_path(token: token)

    assert_selector "#accueil-salut", text: /Marie/
    within "nav[aria-label='#{I18n.t("my_semisto.nav.aria")}']" do
      assert_text I18n.t("my_semisto.nav.home")
      assert_text I18n.t("my_semisto.nav.directory")
      assert_text I18n.t("my_semisto.nav.academy")
      assert_no_text I18n.t("my_semisto.nav.profile") # sorti de la nav → bloc identité
      assert_text I18n.t("my_semisto.nav.semos") # désactivée, mais visible
    end
    # « Mon profil » vit désormais dans le bloc identité (avatar + nom).
    assert_selector "[data-testid=my-identity]"
    assert_button I18n.t("my_semisto.nav.logout")

    freeze_animations
    # État « accueil vide » (membre sans activité) ; l'accueil peuplé + les autres
    # écrans sont capturés par my_semisto_screens_test.rb.
    screenshot_responsive "my-semisto-accueil-vide"
  end
end
