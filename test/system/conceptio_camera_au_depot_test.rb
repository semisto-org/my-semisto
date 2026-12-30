require "application_system_test_case"

# #1384 (ISC-1481/1482) — LE ZOOM TIENT AU DÉPÔT, DANS UN VRAI NAVIGATEUR.
#
# Retour d'usage de Michael, 2026-09-26, en plaçant les 87 plants de « Jardins
# d'ici » : poser un specimen hors d'un patch soumettait un formulaire caché
# `turbo: false`, c'est-à-dire un POST natif, une redirection et un rechargement
# complet — et `connect()` repartait d'une caméra neuve. Le tracé d'un patch, la
# pose d'un élément et celle d'un commentaire passaient par le même chemin.
#
# Ce banc prouve la seule chose qu'aucun test d'intégration ne peut dire : après
# chaque geste, la caméra est EXACTEMENT celle d'avant (même translation, même
# échelle), la page n'a PAS été rechargée (un marqueur posé dans `window`
# survit), l'objet créé est sur le plan sans qu'on ait rien fait, et son panneau
# est ouvert comme le faisait la redirection. La base est lue à part : l'écran
# pourrait mentir, la base non.
#
# Les gestes sont DISPATCHÉS, comme partout sur ce canvas : Selenium ne fait
# naître aucun `pointerdown` sur ce SVG, et le glisser-déposer HTML5 natif ne se
# pilote pas au WebDriver. Le `drop` est donc un vrai `DragEvent` porteur d'un
# `DataTransfer` — le gestionnaire exécuté est le vrai (`stageDrop`), il ne lit
# ni `isTrusted` ni rien que le navigateur réserverait au geste humain.
class ConceptioCameraAuDepotTest < ApplicationSystemTestCase
  # Une caméra zoomée et décalée : le cas du placement, et une valeur que
  # `connect()` (0, 0, 1) ne peut pas reproduire par hasard.
  CAMERA = { x: -900.0, y: -420.0, s: 2.5 }.freeze

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Jardins d'ici", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @scene = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording
    @scene.recordable.update!(width_m: 40, height_m: 22.5, calibration: { "px_per_m" => 40 })

    @noyer = Recording.compose!(bucket: @design, creator: @user,
                                recordable: PaletteItem.new(name: "Juglans regia", common_name: "Noyer",
                                                            strata: "canopy", status: "validated", quantity: 5),
                                title: "Noyer")
    # Un patch dans le quart haut-gauche de la scène : le dépôt DANS un patch
    # compose, le dépôt ailleurs pose un sujet isolé. La caméra de ce banc
    # montre la région centrale, loin de lui.
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @scene,
                                recordable: Patch.new(name: "Verger nord",
                                                      vertices: [ [ 0.52, 0.45 ], [ 0.62, 0.45 ], [ 0.62, 0.6 ], [ 0.52, 0.6 ] ]),
                                title: "Verger nord")
  end

  test "ISC-1481 — le « + » du rail pose un plant isolé sans toucher à la caméra" do
    ouvrir_l_editeur_zoome!

    assert_difference -> { PlantMarker.count }, 1 do
      js_click "[data-testid=rail-add-#{@noyer.recordable.id}]"
      attendre_en_base!("le plant n'a pas été posé") { PlantMarker.count.positive? }
    end
    plant = Recording.where(recordable_type: "PlantMarker").order(:id).last

    assert_geste_sans_rechargement!
    assert_selector "[data-marker-id='#{plant.id}']", wait: ATTENTE_SERVEUR
    assert_selector "turbo-frame#cn-selection [data-testid=marker-panel][data-marker-panel-id='#{plant.id}']",
                    wait: ATTENTE_SERVEUR
    assert_equal @scene.id, plant.parent_id, "hors patch, c'est un sujet isolé — la même action serveur qu'hier"
    assert_selector "[data-testid=rail-count-#{@noyer.recordable.id}]", text: "1 / 5", wait: ATTENTE_SERVEUR
    screenshot_responsive("1384-camera-apres-plus")
  end

  test "ISC-1481 — déposer un plant sur le plan, hors patch, garde la caméra" do
    ouvrir_l_editeur_zoome!
    screenshot_responsive("1384-camera-avant-depot")

    # Le centre de la vue tombe hors du patch (qui vit à droite du centre).
    deposer_sur_la_scene!(@noyer.recordable.id, 0.35, 0.35)
    plant = attendre_en_base!("le plant déposé n'a pas atterri") do
      Recording.where(recordable_type: "PlantMarker", parent_id: @scene.id).order(:id).last
    end

    assert_geste_sans_rechargement!
    assert_selector "[data-marker-id='#{plant.id}']", wait: ATTENTE_SERVEUR
    assert_selector "turbo-frame#cn-selection [data-testid=marker-panel][data-marker-panel-id='#{plant.id}']",
                    wait: ATTENTE_SERVEUR
    screenshot_responsive("1384-camera-apres-depot")

    # Et encore un : le travail réel, c'est 87 fois de suite.
    deposer_sur_la_scene!(@noyer.recordable.id, 0.4, 0.4)
    attendre_en_base!("le second plant n'a pas atterri") do
      Recording.where(recordable_type: "PlantMarker", parent_id: @scene.id).count == 2
    end
    assert_geste_sans_rechargement!
  end

  test "ISC-1481 — déposer DANS un patch compose sans toucher à la caméra" do
    ouvrir_l_editeur_zoome!

    # Le centre du patch, en fraction de la vue courante (caméra comprise).
    deposer_sur_le_monde!(@noyer.recordable.id, 0.57 * 1600, 0.525 * 900)
    attendre_en_base!("la composition n'a pas atterri") do
      @patch.children.active.where(recordable_type: "PatchItem").exists?
    end

    assert_geste_sans_rechargement!
    assert_selector "turbo-frame#cn-selection [data-testid=patch-panel]", text: "Noyer", wait: ATTENTE_SERVEUR
  end

  test "ISC-1482 — fermer le tracé d'un patch garde la caméra, patch sélectionné" do
    ouvrir_l_editeur_zoome!

    js_click "[data-testid=tool-patch]"
    [ [ 0.30, 0.30 ], [ 0.45, 0.30 ], [ 0.30, 0.45 ] ].each { |fx, fy| cliquer_la_scene(fx, fy) }
    assert_selector "[data-concept-canvas-target=help]", visible: true
    js_click "[data-concept-canvas-target=help] button", text: I18n.t("conceptio.editor.help.finish")

    patch = attendre_en_base!("le patch tracé n'a pas atterri") do
      Recording.where(recordable_type: "Patch", bucket_id: @design.id).where.not(id: @patch.id).order(:id).last
    end
    assert_geste_sans_rechargement!
    assert_selector "[data-patch-id='#{patch.id}']", wait: ATTENTE_SERVEUR
    assert_selector "turbo-frame#cn-selection [data-testid=patch-panel]", wait: ATTENTE_SERVEUR
    assert_selector "[data-concept-canvas-target=handles] [data-vertex-index]", count: 3, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=editor-toast]", text: I18n.t("conceptio.editor.toasts.patch_created")
    assert_equal "select", controleur_js("tool"), "comme au retour de la redirection : l'outil Sélection"
  end

  test "ISC-1482 — poser un élément garde la caméra, son panneau ouvert" do
    ouvrir_l_editeur_zoome!

    js_click "[data-testid=tool-animal]"
    cliquer_la_scene(0.4, 0.4)

    wildlife = attendre_en_base!("l'élément de faune n'a pas atterri") do
      Recording.where(recordable_type: "CanvasFeature", bucket_id: @design.id).order(:id).last
    end
    assert_geste_sans_rechargement!
    assert_selector "[data-feature-id='#{wildlife.id}']", wait: ATTENTE_SERVEUR
    assert_selector "turbo-frame#cn-selection [data-testid=feature-panel][data-feature-panel-id='#{wildlife.id}']",
                    wait: ATTENTE_SERVEUR
  end

  test "ISC-1482 — poser un commentaire garde la caméra, son fil ouvert" do
    ouvrir_l_editeur_zoome!
    assert_no_selector "[data-testid=annotations-count]"

    js_click "[data-testid=tool-comment]"
    cliquer_la_scene(0.42, 0.38)
    assert_selector "[data-testid=annotation-composer]", visible: true
    page.execute_script(<<~JS)
      const champ = document.querySelector("[data-testid=annotation-body-input]")
      champ.value = "Le noyer irait-il plutôt ici ?"
      champ.dispatchEvent(new Event("input", { bubbles: true }))
    JS
    js_click "[data-testid=annotation-submit]"

    thread = attendre_en_base!("le commentaire n'a pas atterri") do
      Recording.where(recordable_type: "Annotation", bucket_id: @design.id).order(:id).last
    end
    assert_geste_sans_rechargement!
    assert_selector "[data-annotation-id='#{thread.id}']", wait: ATTENTE_SERVEUR
    assert_selector "turbo-frame#cn-selection [data-testid=annotation-thread]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=annotation-composer]", visible: false
    # Le bouton Commentaires suit, sans rechargement (ISC-1486 + `data-canvas-live`).
    assert_selector "[data-testid=annotations-count]", text: "1", wait: ATTENTE_SERVEUR
  end

  private

  def ouvrir_l_editeur_zoome!
    page.driver.browser.manage.window.resize_to(*DESKTOP)
    sign_in_as @user
    visit project_conception_editor_path(@design)
    attendre_le_canvas!
    page.execute_script("window.__cn1384 = 'vivant'")
    poser_la_camera!(**CAMERA)
    assert_equal CAMERA, camera, "la caméra de départ est posée"
  end

  # LES DEUX PREUVES, ENSEMBLE, APRÈS CHAQUE GESTE. Le marqueur dit « pas de
  # rechargement » ; la caméra dit « pas de recadrage ». L'une sans l'autre ne
  # prouve rien : un rechargement qui restaurerait la caméra passerait la
  # seconde, un recentrage sans rechargement (celui du lien `?annotation=`)
  # passerait la première.
  def assert_geste_sans_rechargement!
    assert_equal "vivant", page.evaluate_script("window.__cn1384"), "la page ne doit PAS avoir été rechargée"
    assert_equal CAMERA, camera, "la caméra doit être exactement celle d'avant le geste"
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

  def controleur_js(field)
    page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector("[data-controller~='concept-canvas']")
        return window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas")[#{field.to_json}]
      })()
    JS
  end

  def camera
    cam = controleur_js("cam")
    { x: cam["x"].to_f, y: cam["y"].to_f, s: cam["s"].to_f }
  end

  def poser_la_camera!(x:, y:, s:)
    page.execute_script(<<~JS, x, y, s)
      ((x, y, s) => {
        const el = document.querySelector("[data-controller~='concept-canvas']")
        const ctrl = window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas")
        ctrl.cam = { x: x, y: y, s: s }
        ctrl.applyCam()
      })(arguments[0], arguments[1], arguments[2])
    JS
  end

  # Un point de la VUE (fraction du SVG à l'écran), où que la caméra soit.
  # Même garde que le banc de parcours : on refuse de dispatcher sur un point
  # qu'un panneau flottant avalerait.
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

  # Un `drop` porteur d'un `DataTransfer`, sur un point de la VUE.
  def deposer_sur_la_scene!(item_id, fx, fy)
    page.execute_script(<<~JS, item_id.to_s, fx, fy)
      ((id, fx, fy) => {
        const svg = document.querySelector("[data-concept-canvas-target=svg]")
        const r = svg.getBoundingClientRect()
        const dt = new DataTransfer()
        dt.setData("text/plain", id)
        svg.dispatchEvent(new DragEvent("drop", {
          bubbles: true, cancelable: true, dataTransfer: dt,
          clientX: r.x + r.width * fx, clientY: r.y + r.height * fy
        }))
      })(arguments[0], arguments[1], arguments[2])
    JS
  end

  # Un `drop` sur un point du MONDE (coordonnées 1600×900) : la caméra est
  # appliquée par le navigateur, via la matrice du groupe monde.
  def deposer_sur_le_monde!(item_id, wx, wy)
    page.execute_script(<<~JS, item_id.to_s, wx, wy)
      ((id, wx, wy) => {
        const svg = document.querySelector("[data-concept-canvas-target=svg]")
        const world = document.querySelector("[data-concept-canvas-target=world]")
        const pt = svg.createSVGPoint()
        pt.x = wx; pt.y = wy
        const ecran = pt.matrixTransform(world.getScreenCTM())
        const dt = new DataTransfer()
        dt.setData("text/plain", id)
        svg.dispatchEvent(new DragEvent("drop", {
          bubbles: true, cancelable: true, dataTransfer: dt, clientX: ecran.x, clientY: ecran.y
        }))
      })(arguments[0], arguments[1], arguments[2])
    JS
  end
end
