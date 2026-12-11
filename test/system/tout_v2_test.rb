require "application_system_test_case"

# v2, « Tout » dans un vrai navigateur : on entre par la feuille « Plus » de la
# barre mobile, on ouvre « Toutes les tâches », on filtre par personne, et
# aucun écran ne déborde à 320, 390 ni 1280 px.
class ToutV2Test < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    Current.set(user: @moi, hub: @hub) do
      @projet = Project.create!(hub: @hub, name: "Verger des Sources au nom assez long pour couper", kind: "circle", creator: @moi)
      [ @moi, @autre ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
      todoset = @projet.install_tool!(kind: "todoset", creator: @moi).root_recording
      @liste = Recording.compose!(bucket: @projet, creator: @moi, parent: todoset, recordable: Todolist.new, title: "Préparer le verger")
    end
    Current.set(user: @moi, hub: @hub) do
      Recording.compose!(bucket: @projet, creator: @moi, parent: @liste, recordable: Todo.new, title: "Commander les greffons")
    end
    Current.set(user: @autre, hub: @hub) do
      Recording.compose!(bucket: @projet, creator: @autre, parent: @liste, recordable: Todo.new,
                         title: "Tailler les pommiers palissés le long du mur sud avant la montée de sève")
    end
  end

  def bascule_sur_le_hub!
    visit hubs_path(ancienne: 1)
    # js_click, pas click_button : un clic posé pendant que Turbo monte la page se perdait (la porte restait sur /hubs).
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "par « Plus », jusqu'aux tâches du hub, filtrées par personne" do
    sign_in_as @moi
    bascule_sur_le_hub!
    en_mobile(largeur: 390, hauteur: 800) do
      visit "/app/"
      js_click("nav[aria-label='Navigation principale'] button[aria-label^='Plus']")
      js_click("[role=dialog] a[href='/app/everything']")
      assert_selector "h1", text: "Tout", wait: ATTENTE_SERVEUR
      js_click("[data-testid=tout-carte-tasks]")
      assert_selector "h1", text: "Toutes les tâches", wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=tout-ligne]", count: 2
      assert_selector "[data-testid=tout-provenance]", text: "Préparer le verger"

      champ = find("[role=combobox]")
      champ.click
      champ.send_keys(@autre.full_name.split.first)
      js_click("[role=listbox] [role=option]")
      assert_selector "[data-testid=tout-ligne]", count: 1, wait: ATTENTE_SERVEUR
      assert_selector "[data-testid=tout-ligne]", text: "Tailler les pommiers"
      assert_includes page.current_url, "person=#{@autre.id}"
      screenshot_fullpage "tout-taches-filtrees"
    end
  end

  # Le serveur ne sait pas échouer sur commande : la page remplace fetch pour
  # l'écran des tâches. Le premier appel échoue tout de suite, le nouvel essai
  # reste en vol jusqu'à `__relacher()`, puis échoue à son tour.
  FETCH_EN_ECHEC = <<~JS.freeze
    (() => {
      const dorigine = window.fetch.bind(window);
      window.__essais = 0;
      window.fetch = (entree, init) => {
        const url = typeof entree === "string" ? entree : entree.url;
        if (!url.includes("/api/v1/my/everything/tasks")) return dorigine(entree, init);
        window.__essais += 1;
        const refus = () => new Response(JSON.stringify({ error: { code: "invalid" } }), { status: 422, headers: { "Content-Type": "application/json" } });
        if (window.__essais === 1) return Promise.resolve(refus());
        return new Promise((ok) => { window.__relacher = () => ok(refus()); });
      };
    })();
  JS

  def focus_sur_reessayer? = page.evaluate_script("document.activeElement?.closest('[data-testid=tout-echec]') !== null && document.activeElement.tagName === 'BUTTON'")

  test "« Réessayer » reste monté pendant le nouvel essai et garde le focus après un nouvel échec" do
    sign_in_as @moi
    bascule_sur_le_hub!
    visit "/app/everything"
    assert_selector "[data-testid=tout-carte-tasks]", wait: ATTENTE_SERVEUR
    page.execute_script(FETCH_EN_ECHEC)
    find("[data-testid=tout-carte-tasks]").click
    bouton = find("[data-testid=tout-echec] button", text: "Réessayer", wait: ATTENTE_SERVEUR)
    assert_selector "[role=alert]", text: "Impossible de charger cette liste."

    bouton.click
    assert_selector "[data-testid=tout-echec] button[aria-disabled=true]", text: "Nouvel essai…", wait: ATTENTE_SERVEUR
    assert focus_sur_reessayer?, "le focus a quitté « Réessayer » pendant le nouvel essai"
    assert_no_text "Chargement…"

    page.execute_script("window.__relacher()")
    assert_selector "[data-testid=tout-echec] button[aria-disabled=false]", text: "Réessayer", wait: ATTENTE_SERVEUR
    assert focus_sur_reessayer?, "le focus n'est pas revenu sur « Réessayer » après le nouvel échec"
    assert_equal 2, page.evaluate_script("window.__essais")
  end

  test "aucun écran de « Tout » ne déborde, à 1280, 390 et 320 px" do
    sign_in_as @moi
    bascule_sur_le_hub!
    chemins = [ "/app/everything" ] + LaTotale::KEYS.map { |k| "/app/everything/#{k}" }
    verifier = lambda do |largeur|
      chemins.each do |chemin|
        visit chemin
        assert_selector "h1", wait: ATTENTE_SERVEUR
        assert_selector "[data-testid=tout-lanceur], [data-testid=tout-liste], [data-testid=tout-vide]", wait: ATTENTE_SERVEUR
        assert_not deborde?, "#{chemin} déborde à #{largeur} px"
      end
    end
    page.current_window.resize_to(1280, 900)
    verifier.call(1280)
    [ 390, 320 ].each { |l| en_mobile(largeur: l, hauteur: 700) { verifier.call(l) } }
  end
end
