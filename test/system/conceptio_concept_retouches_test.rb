require "application_system_test_case"
require "vips"

# #1384 (ISC-1483→1490) — LES RETOUCHES DE L'ONGLET CONCEPT, DANS UN NAVIGATEUR.
#
# Retour d'usage de Michael, 2026-09-26, pendant le placement des plants de
# « Jardins d'ici ». Le banc d'intégration (`conceptio_concept_retouches_test`
# côté `test/integration`) lit le HTML servi : libellés, classes, liste blanche
# des préférences, un seul « Ajouter un fond ». Restent ici les choses qu'aucun
# HTML ne dit : qu'une palette GAGNE réellement de la hauteur, qu'une pastille
# s'élargit au survol et pas au doigt, qu'un panneau reste ouvert sous un clic,
# un Échap et une molette, qu'un décalage avance d'un mètre au sol.
class ConceptioConceptRetouchesTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Jardins d'ici", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording.recordable
    # 100 m de large : un mètre au sol vaut exactement 1 % de la scène, ce qui
    # rend le pas de la pose lisible au centième.
    @concept.update!(width_m: 100, height_m: 56.25)

    @clair = @concept.add_background!(
      { io: StringIO.new(ortho_jpeg([ 232, 214, 170 ])), filename: "drone-automne.jpg", content_type: "image/jpeg" },
      name: "Drone automne 2025"
    )
    @sombre = @concept.add_background!(
      { io: StringIO.new(ortho_jpeg([ 38, 52, 40 ])), filename: "drone-ete.jpg", content_type: "image/jpeg" },
      name: "Drone été 2026"
    )
    # De quoi remplir la palette : sa hauteur se mesure sur une liste qui défile.
    12.times do |i|
      Recording.compose!(bucket: @design, creator: @user,
                         recordable: PaletteItem.new(name: "Ribes nigrum #{i}", common_name: "Cassissier #{i}",
                                                     strata: "shrub", status: "validated", quantity: 3),
                         title: "Cassissier #{i}")
    end
  end

  def ortho_jpeg(base)
    Vips::Image.black(320, 180).new_from_image(base).copy(interpretation: :srgb).cast(:uchar).jpegsave_buffer(Q: 80)
  end

  # ── ISC-1483 ──────────────────────────────────────────────────────────────

  test "ISC-1483 — replier les calques rend leur hauteur à la palette, et le repli survit au rechargement" do
    ouvrir!
    assert_selector "[data-testid=waspa-layer-list] [data-layer-row=plants]", visible: true
    hauteur_avant = hauteur("[data-testid=palette-rail-list]")

    js_click "[data-testid=waspa-layers-toggle]"

    assert_no_selector "[data-testid=waspa-layer-list] [data-layer-row=plants]", visible: true
    assert_equal "false", find("[data-testid=waspa-layers-toggle]")["aria-expanded"]
    assert_equal I18n.t("conceptio.editor.layers_expand"), find("[data-testid=waspa-layers-toggle]")["aria-label"]
    assert_selector "[data-testid=waspa-layers-toggle]", visible: true
    assert_operator hauteur("[data-testid=palette-rail-list]"), :>, hauteur_avant + 100,
      "les cinq lignes de calques (~150 px) reviennent à la liste de la palette"
    attendre_la_preference! { |prefs| prefs&.dig("ui", "layers") == "collapsed" }
    screenshot_responsive("1384-rail-calques-replies")

    visit project_conception_editor_path(@design)
    attendre_le_canvas!
    assert_equal "none", page.evaluate_script(
      "getComputedStyle(document.querySelector('[data-testid=waspa-layer-list]')).display"
    ), "servi replié, pas replié après coup"

    # Le repli global du rail (#1322) reste indépendant : il replie et rouvre le
    # rail sans toucher à celui de la liste.
    page.execute_script('document.body.dispatchEvent(new KeyboardEvent("keydown", { key: "[", bubbles: true }))')
    assert_no_selector "[data-testid=waspa-layers]", visible: true
    page.execute_script('document.body.dispatchEvent(new KeyboardEvent("keydown", { key: "[", bubbles: true }))')
    assert_selector "[data-testid=waspa-layers]", visible: true
    assert_no_selector "[data-testid=waspa-layer-list] [data-layer-row=plants]", visible: true
    attendre_la_preference! { |prefs| prefs&.dig("ui", "rail") == "open" && prefs&.dig("ui", "layers") == "collapsed" }

    js_click "[data-testid=waspa-layers-toggle]"
    assert_selector "[data-testid=waspa-layer-list] [data-layer-row=plants]", visible: true
    attendre_la_preference! { |prefs| prefs&.dig("ui", "layers") == "open" }
  end

  # ── ISC-1486 ──────────────────────────────────────────────────────────────

  test "ISC-1486 — le bouton Commentaires n'est qu'une icône, et il ouvre toujours la liste" do
    ouvrir!
    bouton = find("[data-testid=annotations-button]")
    assert_no_text "💬"
    largeur, hauteur_bouton = page.evaluate_script(
      "(() => { const r = document.querySelector('[data-testid=annotations-button]').getBoundingClientRect(); return [r.width, r.height] })()"
    )
    assert_in_delta hauteur_bouton, largeur, 1, "une pastille carrée, sans libellé"
    assert_equal I18n.t("conceptio.editor.annotations.button", count: 0), bouton["aria-label"]

    js_click "[data-testid=annotations-button]"
    assert_selector "turbo-frame#cn-selection [data-testid=annotations-panel]", wait: ATTENTE_SERVEUR
  end

  # ── ISC-1487 ──────────────────────────────────────────────────────────────

  test "ISC-1487 — la bande basse : des icônes au repos, le libellé au survol et au focus" do
    ouvrir!
    %w[data-layers sketch survey view-settings].each do |nom|
      pastille = "[data-testid=band-pill-#{nom}]"
      assert_libelle_plie!(pastille)
      l, h = rect(pastille).values_at("width", "height")
      assert_in_delta h, l, 1.5, "#{nom} : une pastille carrée au repos"
      assert page.find(pastille)["aria-label"].present?, "#{nom} porte son nom accessible"
    end
    assert_libelle_plie!("[data-testid=offline-toggle]")
    assert_no_selector "[data-testid=walonmap-badge]", visible: true
    screenshot_responsive("1384-bande-repos")

    # Au survol : le libellé se déplie, le badge WalOnMap avec lui.
    assert page.evaluate_script("matchMedia('(hover: hover)').matches"), "le poste de test survole"
    find("[data-testid=band-pill-data-layers]").hover
    assert_libelle_deplie!("[data-testid=band-pill-data-layers]")
    assert_selector "[data-testid=walonmap-badge]", visible: true
    screenshot_responsive("1384-bande-survol")
    find("[data-testid=canvas-zoom]").hover
    assert_libelle_plie!("[data-testid=band-pill-data-layers]")

    # Au clavier : Tab depuis le bouton immersif atteint la pastille, qui se déplie.
    page.execute_script("document.querySelector('[data-testid=immersive-toggle]').focus()")
    page.driver.browser.action.send_keys(:tab).perform
    assert_equal "band-pill-data-layers", page.evaluate_script("document.activeElement.dataset.testid")
    assert_libelle_deplie!("[data-testid=band-pill-data-layers]")

    # Le clic ouvre le panneau, et un seul panneau à la fois (ISC-1223).
    js_click "[data-testid=band-pill-sketch]"
    assert_selector "[data-testid=sketch-panel][open]"
    js_click "[data-testid=band-pill-view-settings]"
    assert_selector "[data-testid=view-settings][open]"
    assert_no_selector "[data-testid=sketch-panel][open]"
  end

  test "ISC-1487 — sans survol (tactile) la pastille reste une icône ; sous reduced-motion, pas de transition" do
    ouvrir!
    # La règle de survol vit sous `@media (hover: hover)` : c'est elle, lue dans
    # la feuille servie, qui garantit qu'un écran sans survol n'y entre jamais.
    conditions = page.evaluate_script(<<~JS)
      (() => {
        const out = []
        const visit = (rules, media) => {
          for (const r of rules) {
            if (r.cssRules && r.conditionText !== undefined) visit(r.cssRules, r.conditionText)
            else if (r.selectorText && r.selectorText.includes("group-hover\\\\:max-w-64")) out.push(media)
            else if (r.cssRules) visit(r.cssRules, media)
          }
        }
        for (const s of document.styleSheets) { try { visit(s.cssRules, null) } catch (e) {} }
        return out
      })()
    JS
    assert_not_empty conditions, "la règle de dépliage au survol est servie"
    assert conditions.all? { |c| c.to_s.delete(" ") == "(hover:hover)" }, "elle ne vit que sous (hover: hover) : #{conditions.inspect}"

    # Et au comportement : un écran tactile émulé ne survole pas, la pastille
    # reste une icône, et le toucher ouvre directement le panneau.
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true, maxTouchPoints: 5)
    begin
      assert_not page.evaluate_script("matchMedia('(hover: hover)').matches"), "le poste émulé est tactile"
      find("[data-testid=band-pill-survey]").hover
      assert_libelle_plie!("[data-testid=band-pill-survey]")
      js_click "[data-testid=band-pill-survey]"
      assert_selector "[data-testid=survey-panel][open]", wait: ATTENTE_SERVEUR
    ensure
      page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
    end

    # Le banc lance Chrome avec `--force-prefers-reduced-motion`
    # (`application_system_test_case`) : l'état par défaut EST le cas réduit.
    assert page.evaluate_script("matchMedia('(prefers-reduced-motion: reduce)').matches")
    assert_equal "none", transition_du_libelle["property"], "la transition est coupée sous prefers-reduced-motion"

    # Hors reduced-motion : largeur et opacité, 200 ms.
    emuler_media!([ { name: "prefers-reduced-motion", value: "no-preference" } ])
    begin
      assert_not page.evaluate_script("matchMedia('(prefers-reduced-motion: reduce)').matches")
      transition = transition_du_libelle
      assert_includes transition["property"], "max-width"
      assert_includes transition["property"], "opacity"
      assert_equal "0.2s", transition["duration"].split(",").first.strip, "≈ 200 ms hors reduced-motion"
    ensure
      emuler_media!([ { name: "prefers-reduced-motion", value: "" } ])
    end
  end

  # ── ISC-1488 ──────────────────────────────────────────────────────────────

  test "ISC-1488 — les fonds vivent dans « Paramètres de la vue » et s'y choisissent sans recharger" do
    ouvrir!
    assert_no_selector "[data-testid=waspa-layers] [data-testid=backgrounds]", visible: :all
    ouvrir_les_parametres!
    assert_selector "[data-canvas-panel=view-settings] [data-testid=backgrounds]", visible: true
    premiere = page.evaluate_script(<<~JS)
      document.querySelector("[data-canvas-panel=view-settings] > [data-testid=backgrounds]") ===
        document.querySelector("[data-canvas-panel=view-settings]").querySelector("[data-testid=backgrounds], [data-testid=orientation-panel], [data-testid=scale-section]")
    JS
    assert premiere, "la section des fonds est la PREMIÈRE du panneau"
    assert_selector "[data-testid=background-add]", count: 1
    assert_no_selector "[data-testid=background-upload]", visible: :all
    screenshot_responsive("1384-parametres-fonds")

    page.execute_script("window.__cn1384 = 'vivant'")
    js_click "[data-testid=background-choose-#{@sombre.id}]"
    assert_equal @sombre.id.to_s, id_du_fond
    assert_equal "vivant", page.evaluate_script("window.__cn1384")
  end

  test "ISC-1488 — un lecteur choisit son fond depuis le panneau, sans aucun geste d'écriture" do
    ouvrir!
    find("[data-testid=role-switch] summary").click
    find("[data-testid=role-reader]").click
    assert_selector "[data-testid=reader-banner]"
    attendre_le_canvas!

    ouvrir_les_parametres!
    assert_selector "[data-testid=background-choose-#{@sombre.id}]", visible: true
    assert_no_selector "[data-testid=background-menu-#{@sombre.id}]", visible: :all
    assert_no_selector "[data-testid=background-add]", visible: :all
    js_click "[data-testid=background-choose-#{@sombre.id}]"
    assert_equal @sombre.id.to_s, id_du_fond
  end

  test "ISC-1488 — hors ligne, le panneau reste pour choisir le fond ; ce qui écrit s'efface" do
    ouvrir!
    page.execute_script(<<~JS)
      const el = document.querySelector("[data-controller~='concept-canvas']")
      const ctrl = window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas")
      ctrl.offline ||= { active: false, preloading: false, pending: 0 }
      ctrl.enterOfflineFocus()
    JS
    begin
      assert_selector "[data-testid=band-pill-view-settings]", visible: true
      ouvrir_les_parametres!
      assert_selector "[data-testid=background-choose-#{@sombre.id}]", visible: true
      %W[background-menu-#{@sombre.id} background-add orientation-panel scale-section].each do |ecriture|
        assert_no_selector "[data-testid=#{ecriture}]", visible: true
      end
      js_click "[data-testid=background-choose-#{@sombre.id}]"
      assert_equal @sombre.id.to_s, id_du_fond
    ensure
      page.execute_script(<<~JS)
        const el = document.querySelector("[data-controller~='concept-canvas']")
        window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas").exitOfflineFocus()
      JS
    end
  end

  # ── ISC-1489 + ISC-1490 ───────────────────────────────────────────────────

  test "ISC-1489/1490 — la pose avance d'un mètre, et son panneau ne se ferme qu'à la croix" do
    ouvrir!
    ouvrir_les_parametres!
    js_click "[data-testid=background-menu-#{@clair.id}] > summary"
    js_click "[data-testid=background-pose-#{@clair.id}]"
    assert_selector "[data-testid=background-pose-panel]", visible: true
    assert_equal "0.5", opacite_du_fond

    # ISC-1489 — un clic, un mètre au sol : 1 % d'une scène de 100 m.
    js_click "[data-testid=pose-offset-1-0]"
    assert_selector "[data-testid=pose-offset-value]", text: "1 m · 0 m"
    js_click "[data-testid=pose-offset-0-1]"
    assert_selector "[data-testid=pose-offset-value]", text: "1 m · 1 m"
    assert_in_delta 0.01, page.find("[data-testid=background-row-#{@clair.id}]", visible: :all)["data-pose-dx"].to_f, 1e-9

    # ISC-1490 — rien de ce qui se fait EN REGARDANT le plan ne le referme.
    # Ouvrir un tiroir de la bande : le tiroir s'ouvre, la pose reste.
    js_click "[data-testid=band-pill-sketch]"
    assert_selector "[data-testid=sketch-panel][open]"
    assert_selector "[data-testid=background-pose-panel]", visible: true
    # Clic sur le plan (outil Sélection → `dismissPanels`) : le tiroir Croquis se
    # ferme comme avant (#1193), la pose reste.
    cliquer_la_scene(0.5, 0.3)
    assert_no_selector "[data-testid=sketch-panel][open]"
    assert_selector "[data-testid=background-pose-panel]", visible: true
    page.execute_script('document.body.dispatchEvent(new KeyboardEvent("keydown", { key: "Escape", bubbles: true }))')
    assert_selector "[data-testid=background-pose-panel]", visible: true
    page.execute_script(<<~JS)
      const svg = document.querySelector("[data-concept-canvas-target=svg]")
      const r = svg.getBoundingClientRect()
      svg.dispatchEvent(new WheelEvent("wheel", { bubbles: true, cancelable: true, deltaY: -120,
                                                  clientX: r.x + r.width / 2, clientY: r.y + r.height / 2 }))
    JS
    assert_selector "[data-testid=background-pose-panel]", visible: true
    assert_equal "0.5", opacite_du_fond, "le fond reste voilé tant qu'on cale"
    screenshot_responsive("1384-pose-collante")

    js_click "[data-testid=close-background-pose]"
    assert_no_selector "[data-testid=background-pose-panel]", visible: true
    assert_equal "", opacite_du_fond, "la croix rend au fond sa pleine opacité"
  end

  private

  def ouvrir!
    page.driver.browser.manage.window.resize_to(*DESKTOP)
    sign_in_as @user
    visit project_conception_editor_path(@design)
    attendre_le_canvas!
  end

  def ouvrir_les_parametres!
    js_click "[data-testid=band-pill-view-settings]"
    assert_selector "[data-testid=view-settings][open]"
  end

  def attendre_le_canvas!
    attendre_en_base!("le contrôleur `concept-canvas` ne s'est jamais connecté") do
      page.evaluate_script(<<~JS)
        (() => {
          const el = document.querySelector("[data-controller~='concept-canvas']")
          return !!(el && window.Stimulus &&
                    window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas"))
        })()
      JS
    end
  end

  def attendre_la_preference!(&condition)
    attendre_en_base!("la préférence n'a pas atterri") do
      prefs = @user.reload.view_preference("conceptio:layers:#{@design.id}")
      condition.call(prefs) ? prefs : nil
    end
  end

  def rect(selecteur)
    page.evaluate_script(<<~JS)
      (() => { const r = document.querySelector(#{selecteur.to_json}).getBoundingClientRect(); return { width: r.width, height: r.height } })()
    JS
  end

  def hauteur(selecteur) = rect(selecteur)["height"].to_f

  # Le libellé plié : largeur nulle ET transparent. Mesuré au rendu, après la
  # fin de la transition — l'assertion attend, elle ne dort pas.
  def assert_libelle_plie!(pastille)
    attendre_en_base!("#{pastille} : le libellé devait être plié") do
      etat_du_libelle(pastille).then { |l| l["width"].to_f < 0.5 && l["opacity"].to_f < 0.01 }
    end
  end

  def assert_libelle_deplie!(pastille)
    attendre_en_base!("#{pastille} : le libellé devait être déplié") do
      etat_du_libelle(pastille).then { |l| l["width"].to_f > 40 && l["opacity"].to_f > 0.99 }
    end
  end

  def etat_du_libelle(pastille)
    page.evaluate_script(<<~JS)
      (() => {
        const l = document.querySelector(#{"#{pastille} [data-band-label]".to_json})
        return { width: l.getBoundingClientRect().width, opacity: getComputedStyle(l).opacity }
      })()
    JS
  end

  def transition_du_libelle
    page.evaluate_script(<<~JS)
      (() => {
        const s = getComputedStyle(document.querySelector("[data-testid=band-pill-survey] [data-band-label]"))
        return { property: s.transitionProperty, duration: s.transitionDuration }
      })()
    JS
  end

  def emuler_media!(features)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: features)
  end

  def id_du_fond
    page.evaluate_script('document.querySelector("[data-testid=background-image]").dataset.backgroundId')
  end

  def opacite_du_fond
    page.evaluate_script('document.querySelector("[data-testid=background-image]").style.opacity')
  end

  def cliquer_la_scene(fx, fy)
    page.execute_script(<<~JS, fx, fy)
      ((fx, fy) => {
        const svg = document.querySelector("[data-concept-canvas-target=svg]")
        const r = svg.getBoundingClientRect()
        const x = r.x + r.width * fx, y = r.y + r.height * fy
        const cible = document.elementFromPoint(x, y)
        if (!cible || !svg.contains(cible)) throw new Error(`(${fx}, ${fy}) tombe hors de la scène`)
        cible.dispatchEvent(new PointerEvent("pointerdown", {
          bubbles: true, cancelable: true, composed: true,
          clientX: x, clientY: y, button: 0, buttons: 1, pointerType: "mouse", isPrimary: true
        }))
      })(arguments[0], arguments[1])
    JS
  end
end
