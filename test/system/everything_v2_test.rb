require "application_system_test_case"

# v2, « Tout » dans un vrai navigateur : on entre par la feuille « Plus » de la
# barre mobile, on ouvre « Toutes les tâches », on filtre par personne, et
# aucun écran ne déborde à 320, 390 ni 1280 px.
class EverythingV2Test < ApplicationSystemTestCase
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    Current.set(user: @me, hub: @hub) do
      @project = Project.create!(hub: @hub, name: "Verger des Sources au nom assez long pour couper", kind: "circle", creator: @me)
      [ @me, @other_one ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
      todoset = @project.install_tool!(kind: "todoset", creator: @me).root_recording
      @selected_list = Recording.compose!(bucket: @project, creator: @me, parent: todoset, recordable: Todolist.new, title: "Préparer le verger")
    end
    Current.set(user: @me, hub: @hub) do
      Recording.compose!(bucket: @project, creator: @me, parent: @selected_list, recordable: Todo.new, title: "Commander les greffons")
    end
    Current.set(user: @other_one, hub: @hub) do
      Recording.compose!(bucket: @project, creator: @other_one, parent: @selected_list, recordable: Todo.new,
                         title: "Tailler les pommiers palissés le long du mur sud avant la montée de sève")
    end
  end

  def switched_to_hub!
    visit hubs_path(ancienne: 1)
    # js_click, pas click_button : un clic posé pendant que Turbo monte la page se perdait (la porte restait sur /hubs).
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, ignore_query: true, wait: SERVER_WAIT
  end

  def overflows? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "par « Plus », jusqu'aux tâches du hub, filtrées par personne" do
    sign_in_as @me
    switched_to_hub!
    on_mobile(largeur: 390, hauteur: 800) do
      visit "/app/"
      js_click("nav[aria-label='Navigation principale'] button[aria-label^='Plus']")
      js_click("[role=dialog] a[href='/app/everything']")
      assert_selector "h1", text: "Tout", wait: SERVER_WAIT
      js_click("[data-testid=tout-carte-tasks]")
      assert_selector "h1", text: "Toutes les tâches", wait: SERVER_WAIT
      assert_selector "[data-testid=tout-ligne]", count: 2
      assert_selector "[data-testid=tout-provenance]", text: "Préparer le verger"

      field = find("[role=combobox]")
      field.click
      field.send_keys(@other_one.full_name.split.first)
      js_click("[role=listbox] [role=option]")
      assert_selector "[data-testid=tout-ligne]", count: 1, wait: SERVER_WAIT
      assert_selector "[data-testid=tout-ligne]", text: "Tailler les pommiers"
      assert_includes page.current_url, "person=#{@other_one.id}"
      screenshot_fullpage "tout-taches-filtrees"
    end
  end

  # Le serveur ne sait pas échouer sur commande : la page remplace fetch pour
  # l'écran des tâches. Le premier appel échoue tout de suite, le nouvel essai
  # reste en vol jusqu'à `__relacher()`, puis échoue à son tour.
  FAILED_FETCH = <<~JS.freeze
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

  def focus_on_retry? = page.evaluate_script("document.activeElement?.closest('[data-testid=tout-echec]') !== null && document.activeElement.tagName === 'BUTTON'")

  test "« Réessayer » reste monté pendant le nouvel essai et garde le focus après un nouvel échec" do
    sign_in_as @me
    switched_to_hub!
    visit "/app/everything"
    assert_selector "[data-testid=tout-carte-tasks]", wait: SERVER_WAIT
    page.execute_script(FAILED_FETCH)
    find("[data-testid=tout-carte-tasks]").click
    button = find("[data-testid=tout-echec] button", text: "Réessayer", wait: SERVER_WAIT)
    assert_selector "[role=alert]", text: "Impossible de charger cette liste."

    button.click
    assert_selector "[data-testid=tout-echec] button[aria-disabled=true]", text: "Nouvel essai…", wait: SERVER_WAIT
    assert focus_on_retry?, "le focus a quitté « Réessayer » pendant le nouvel essai"
    assert_no_text "Chargement…"

    page.execute_script("window.__relacher()")
    assert_selector "[data-testid=tout-echec] button[aria-disabled=false]", text: "Réessayer", wait: SERVER_WAIT
    assert focus_on_retry?, "le focus n'est pas revenu sur « Réessayer » après le nouvel échec"
    assert_equal 2, page.evaluate_script("window.__essais")
  end

  test "aucun écran de « Tout » ne déborde, à 1280, 390 et 320 px" do
    sign_in_as @me
    switched_to_hub!
    paths = [ "/app/everything" ] + EverythingView::KEYS.map { |k| "/app/everything/#{k}" }
    check = lambda do |width|
      paths.each do |path|
        visit path
        assert_selector "h1", wait: SERVER_WAIT
        assert_selector "[data-testid=tout-lanceur], [data-testid=tout-liste], [data-testid=tout-vide]", wait: SERVER_WAIT
        assert_not overflows?, "#{path} déborde à #{width} px"
      end
    end
    page.current_window.resize_to(1280, 900)
    check.call(1280)
    [ 390, 320 ].each { |l| on_mobile(largeur: l, hauteur: 700) { check.call(l) } }
  end
end
