require "application_system_test_case"

# ISC-918→924 (#1045) — LE PARCOURS D'ACCUEIL, DE BOUT EN BOUT.
#
# Deux bancs, et c'est voulu : le chemin long (les trois découvertes) et le
# raccourci (« Passer »). Le critère dit qu'ils arrivent AU MÊME ENDROIT — si
# seul le chemin long était gardé, « Passer » pourrait mener nulle part sans que
# rien ne rougisse.
#
# Le parcours ne se connecte PAS avec `sign_in_as` : il ouvre la session
# lui-même, et c'est précisément ce qu'ISC-921 promet. Le prouver demande donc
# de l'emprunter comme une personne le ferait, sans raccourci de banc.
class WelcomeScreenTest < ApplicationSystemTestCase
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    WelcomeScreen.store!(@hub, true)

    @attendue = User.create!(email_address: "attendue-sys@example.com", full_name: "Alice Attendue",
                             password: SecureRandom.hex(16))
    Membership.create!(user: @attendue, hub: @hub, role: "member")

    @projet = Project.create!(hub: @hub, name: "Jardin des Fraises", kind: "circle",
                              creator: @admin, access: "invite_only")
    @projet.project_memberships.create!(user: @attendue)
  end

  test "le parcours complet mène de la liste à l'accueil, la fête comprise" do
    visit welcome_path
    assert_selector "[data-testid=welcome-people]", wait: ATTENTE_SERVEUR
    assert_text "Alice Attendue"
    screenshot_responsive("welcome-liste")

    # ISC-920 — le clic mène à la confirmation, PAS au mot de passe.
    js_click "[data-testid=welcome-person-#{@attendue.id}]"
    assert_selector "[data-testid=welcome-confirm-person]", wait: ATTENTE_SERVEUR
    assert_text @attendue.email_address
    # Le LIBELLÉ, pas seulement le bouton : la clé s'appelait `yes:`, que YAML 1.1
    # lit comme le booléen `true` — la traduction n'existait pas et le bouton
    # affichait « Yes » au milieu d'une page française. Un test qui ne regarde
    # que le testid laisse repasser exactement ce défaut.
    assert_equal I18n.t("welcome.confirm.accept"),
                 find("[data-testid=welcome-confirm-yes]").text.strip
    screenshot_responsive("welcome-confirmation")

    js_click "[data-testid=welcome-confirm-yes]"
    assert_selector "[data-testid=welcome-password]", wait: ATTENTE_SERVEUR

    poser_mot_de_passe

    # ISC-922 — ses vrais projets.
    assert_selector "[data-testid=welcome-projects]", wait: ATTENTE_SERVEUR
    assert_text "Jardin des Fraises"

    # ISC-923 — les trois découvertes, dans l'ordre.
    js_click "[data-testid=welcome-projects-next]"
    assert_text I18n.t("welcome.nova.title"), wait: ATTENTE_SERVEUR
    js_click "[data-testid=welcome-next]"
    assert_text I18n.t("welcome.tools.title"), wait: ATTENTE_SERVEUR
    js_click "[data-testid=welcome-next]"
    assert_text I18n.t("welcome.meeting.title"), wait: ATTENTE_SERVEUR

    js_click "[data-testid=welcome-finish]"

    # ISC-924 — l'arrivée est celle de la maison, et elle fait la fête.
    assert_selector "[data-testid=welcome-celebration][open]", wait: ATTENTE_SERVEUR
    screenshot_responsive("welcome-arrivee")

    js_click "[data-testid=welcome-celebration-close]"
    assert_no_selector "[data-testid=welcome-celebration][open]", wait: ATTENTE_SERVEUR

    # La modale ne revient pas : le drapeau vivait dans le flash, consommé.
    visit root_path
    assert_no_selector "[data-testid=welcome-celebration][open]", wait: ATTENTE_SERVEUR
  end

  test "« Passer » arrive exactement au même endroit" do
    visit welcome_path
    js_click "[data-testid=welcome-person-#{@attendue.id}]"
    js_click "[data-testid=welcome-confirm-yes]"
    assert_selector "[data-testid=welcome-password]", wait: ATTENTE_SERVEUR
    poser_mot_de_passe

    assert_selector "[data-testid=welcome-skip]", wait: ATTENTE_SERVEUR
    js_click "[data-testid=welcome-skip]"

    assert_selector "[data-testid=welcome-celebration][open]", wait: ATTENTE_SERVEUR
  end

  test "éteint, l'écran n'existe pas" do
    WelcomeScreen.store!(@hub, false)
    visit welcome_path
    assert_no_selector "[data-testid=welcome-people]"
    assert_no_text "Alice Attendue"
  end

  # C11 : l'habit des écrans du compte, à 320 px comme à 1280 px. Chaque
  # écran du parcours est rendu à la largeur d'un petit téléphone puis d'un
  # bureau, et aucun ne déborde : une liste de noms longs, un mot de passe et
  # deux boutons sur une ligne sont justement ce qui pousse un écran.
  test "aucun écran du parcours ne déborde, à 320 comme à 1280 px" do
    @attendue.update!(full_name: "Alice Attendue-de-la-Grande-Pépinière-Communautaire-du-Plateau")
    ecrans = lambda do
      [ welcome_discover_path("nova"), welcome_discover_path("tools"), welcome_discover_path("meeting"), welcome_projects_path ].each do |chemin|
        visit chemin
        assert_selector "[data-testid=welcome-skip]", wait: ATTENTE_SERVEUR
        assert_selector "h1", count: 1
        assert_not deborde?, "#{chemin} déborde"
      end
    end

    en_mobile(largeur: 320, hauteur: 700) do
      visit welcome_path
      assert_selector "[data-testid=welcome-people]", wait: ATTENTE_SERVEUR
      assert_not deborde?, "la liste déborde à 320 px"
      js_click "[data-testid=welcome-person-#{@attendue.id}]"
      assert_selector "[data-testid=welcome-confirm-person]", wait: ATTENTE_SERVEUR
      assert_not deborde?, "la confirmation déborde à 320 px"
      js_click "[data-testid=welcome-confirm-yes]"
      assert_selector "[data-testid=welcome-password]", wait: ATTENTE_SERVEUR
      assert_not deborde?, "le mot de passe déborde à 320 px"
      assert_equal "welcome-password", page.evaluate_script("document.activeElement.dataset.testid")
      poser_mot_de_passe
      assert_selector "[data-testid=welcome-projects]", wait: ATTENTE_SERVEUR
      ecrans.call
    end

    page.current_window.resize_to(1280, 900)
    ecrans.call
    visit welcome_path
    assert_selector "[data-testid=welcome-screen] h1", wait: ATTENTE_SERVEUR
    assert_not deborde?, "la liste déborde à 1280 px"
  end

  private

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  # Saisie et soumission par les helpers déterministes du banc : sous charge, un
  # clic ou une frappe synthétique se perd par intermittence (voir le registre
  # des rouges de #1042 en tête d'`application_system_test_case`).
  def poser_mot_de_passe(mot = "mot-de-passe-du-jour")
    js_fill "password", mot
    js_fill "password_confirmation", mot
    js_submit "[data-testid=welcome-password-submit]"
  end
end
