require "application_system_test_case"

# La barre mobile de l'app v2 (Shell) : à 320 et 390 px en émulation d'appareil,
# ni elle ni la page n'élargissent le viewport de mise en page, la barre tient
# dans l'écran moins ses marges, et la feuille « Plus » garde des cibles de 44 px.
# Avec TOUTES les lentilles du hub (Finances, Administratif, Academy, Contacts…) :
# c'est la barre la plus chargée, et la largeur a été vue à 597 px sur les
# écrans de Finances.
class BarreMobileTest < ApplicationSystemTestCase
  MESURE = <<~JS
    (() => {
      const nav = document.querySelectorAll("nav[aria-label='Navigation principale']")[1];
      return {
        client: document.documentElement.clientWidth,
        scroll: document.documentElement.scrollWidth,
        inner: window.innerWidth,
        barre: Math.round(nav.getBoundingClientRect().width),
        droite: Math.round(nav.getBoundingClientRect().right),
      };
    })()
  JS

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    admin = Membership.find_or_create_by!(user: @user, hub: @hub)
    admin.update!(role: "admin")
    InterfaceGrant::HUB_INTERFACES.each do |interface|
      InterfaceGrant.find_or_create_by!(user: @user, hub: @hub, interface: interface) { |g| g.granted_by = @user }
    end
  end

  test "à 320 et 390 px, la barre tient dans l'écran et « Plus » garde des cibles de 44 px" do
    sign_in_as @user
    visit hubs_path
    within("[data-testid=hub-list] li", text: @hub.name) { click_button I18n.t("hubs.switch") }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR

    [ 320, 390 ].each do |largeur|
      en_mobile(largeur: largeur, hauteur: 700) do
        %w[/app /app/finances /app/administratif /app/academy /app/contacts /app/projets /app/account].each do |chemin|
          visit chemin
          assert_selector "h1", wait: ATTENTE_SERVEUR
          m = page.evaluate_script(MESURE)
          assert_equal [ largeur, largeur, largeur ], m.values_at("client", "scroll", "inner"), "#{chemin} à #{largeur} px : #{m.inspect}"
          assert_operator m["barre"], :<=, largeur - 12, "barre trop large à #{largeur} px sur #{chemin} : #{m.inspect}"
          assert_operator m["droite"], :<=, largeur, "barre hors écran à #{largeur} px sur #{chemin} : #{m.inspect}"
        end

        find("button[aria-label^='Plus']").click
        feuille = find("[role=dialog][aria-label='Plus de destinations']")
        m = page.evaluate_script(MESURE)
        assert_equal [ largeur, largeur ], m.values_at("client", "scroll"), "feuille ouverte à #{largeur} px : #{m.inspect}"
        hauteurs = feuille.all("a, button", minimum: 3).map { |el| el.evaluate_script("this.getBoundingClientRect().height") }
        assert(hauteurs.all? { |h| h >= 44 }, "une cible de la feuille fait moins de 44 px : #{hauteurs.inspect}")
        larg = feuille.evaluate_script("this.getBoundingClientRect().right")
        assert_operator larg, :<=, largeur
      end
    end
  end
end
