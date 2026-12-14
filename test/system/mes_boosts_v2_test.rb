require "application_system_test_case"

# v2, « Mes boosts » dans un vrai navigateur : on entre par la feuille « Plus »,
# on voit la carte de l'élément boosté et ses pastilles, on bascule l'avis
# « toutes les 3 heures » ; et la page ne déborde ni à 1280, ni à 390, ni à 320 px.
class MesBoostsV2Test < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @moi.update!(boost_notifications: false)
    Current.set(user: @moi, hub: @hub) do
      projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @moi)
      [ @moi, @autre ].each { |u| projet.project_memberships.find_or_create_by!(user: u) }
      tableau = projet.install_tool!(kind: "message_board", name: "Annonces", creator: @moi).root_recording
      @message = Recording.compose!(bucket: projet, creator: @moi, parent: tableau,
                                    recordable: Message.new(body: "Le verger est planté, avec ses haies et ses mares."),
                                    title: "Annonce du verger au titre assez long pour se couper à 320 px")
    end
    @message.boost!(booster: @autre, content: "Bravo, la haie !")
  end

  def bascule_sur_le_hub!
    visit hubs_path(ancienne: 1)
    # js_click, pas click_button : un clic posé pendant que Turbo monte la page se perdait (la porte restait sur /hubs).
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "par « Plus », jusqu'à mes boosts, et l'avis « toutes les 3 heures » se bascule" do
    sign_in_as @moi
    bascule_sur_le_hub!
    en_mobile(largeur: 390, hauteur: 800) do
      visit "/app/"
      js_click("nav[aria-label='Navigation principale'] button[aria-label^='Plus']")
      js_click("[role=dialog] a[href='/app/boosts']")
      assert_selector "h1", text: "Mes boosts", wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=boosts-carte]", text: "Annonce du verger"
      assert_selector "[data-testid=boosts-pastille]", text: "Bravo, la haie !"
      assert_selector "[data-testid=boosts-carte] a[href='/app/projets/#{@message.bucket_id}/messages/#{@message.id}']"

      find("[role=switch]").click
      assert_selector "[role=switch][aria-checked=true]", wait: ATTENTE_SERVEUR
      attendre_en_base!("l'avis n'a pas été enregistré") { @moi.reload.boost_notifications? }
      screenshot_fullpage "mes-boosts"
    end
  end

  # Le serveur ne sait pas échouer sur commande : la page remplace fetch pour
  # la lecture des boosts. Le premier appel échoue tout de suite, le nouvel
  # essai reste en vol jusqu'à `__relacher()`, puis échoue à son tour.
  FETCH_EN_ECHEC = <<~JS.freeze
    (() => {
      const dorigine = window.fetch.bind(window);
      window.__essais = 0;
      window.fetch = (entree, init) => {
        const url = typeof entree === "string" ? entree : entree.url;
        if (!url.endsWith("/api/v1/my/boosts")) return dorigine(entree, init);
        window.__essais += 1;
        const refus = () => new Response(JSON.stringify({ error: { code: "invalid" } }), { status: 422, headers: { "Content-Type": "application/json" } });
        if (window.__essais === 1) return Promise.resolve(refus());
        return new Promise((ok) => { window.__relacher = () => ok(refus()); });
      };
    })();
  JS

  def focus_sur_reessayer? = page.evaluate_script("document.activeElement?.closest('[data-testid=boosts-echec]') !== null && document.activeElement.tagName === 'BUTTON'")

  test "« Réessayer » reste monté pendant le nouvel essai et garde le focus après un nouvel échec" do
    sign_in_as @moi
    bascule_sur_le_hub!
    en_mobile(largeur: 390, hauteur: 800) do
      visit "/app/"
      assert_selector "nav[aria-label='Navigation principale']", wait: ATTENTE_SERVEUR
      page.execute_script(FETCH_EN_ECHEC)
      js_click("nav[aria-label='Navigation principale'] button[aria-label^='Plus']")
      js_click("[role=dialog] a[href='/app/boosts']")
      bouton = find("[data-testid=boosts-echec] button", text: "Réessayer", wait: ATTENTE_SERVEUR)

      bouton.click
      assert_selector "[data-testid=boosts-echec] button[aria-disabled=true]", text: "Nouvel essai…", wait: ATTENTE_SERVEUR
      assert focus_sur_reessayer?, "le focus a quitté « Réessayer » pendant le nouvel essai"

      page.execute_script("window.__relacher()")
      assert_selector "[data-testid=boosts-echec] button[aria-disabled=false]", text: "Réessayer", wait: ATTENTE_SERVEUR
      assert focus_sur_reessayer?, "le focus n'est pas revenu sur « Réessayer » après le nouvel échec"
      assert_equal 2, page.evaluate_script("window.__essais")
    end
  end

  test "« Mes boosts » ne déborde pas, à 1280, 390 et 320 px, même avec un titre et un boost sans espace" do
    # Un titre et un boost d'un seul tenant, sans espace où couper.
    long = Current.set(user: @moi, hub: @hub) do
      Recording.compose!(bucket: @message.bucket, creator: @moi, parent: @message.parent,
                         recordable: Message.new(body: "Corps"), title: "Vergerhaiesmaresetsentiersdudomainesansaucuneespacepourcouper")
    end
    long.boost!(booster: @autre, content: "Brrrraaaavooooo!")
    sign_in_as @moi
    bascule_sur_le_hub!
    page.current_window.resize_to(1280, 900)
    visit "/app/boosts"
    assert_selector "[data-testid=boosts-carte]", wait: ATTENTE_SERVEUR
    assert_not deborde?, "« Mes boosts » déborde à 1280 px"
    [ 390, 320 ].each do |largeur|
      en_mobile(largeur: largeur, hauteur: 700) do
        visit "/app/boosts"
        assert_selector "[data-testid=boosts-carte]", wait: ATTENTE_SERVEUR
        assert_not deborde?, "« Mes boosts » déborde à #{largeur} px"
      end
    end
  end
end
