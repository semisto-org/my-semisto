require "application_system_test_case"

# Epic #1014, Phase 4 (ISC-848) — L'ÉDITEUR AU NAVIGATEUR, DE BOUT EN BOUT.
#
# Ce banc éprouve la seule chose qu'aucun test d'intégration ne dit : que le
# parcours réel tient une fois les routes déplacées. On entre par la PAGE DE
# L'OUTIL (`/concepts/:id`, shell Projecto), on ouvre l'éditeur depuis elle, on
# trace un patch, on compose, on annote, on sauvegarde une version — quatre
# gestes qui frappent quatre endpoints différents de `/conception/…` — puis on
# ressort par la porte, qui doit ramener à la page de l'outil et non dans une
# lentille où l'on n'était jamais entré.
#
# ET LA CONSOLE COMPTE. Un déplacement de routes casse en silence : une URL
# rendue côté Rails dans un `data-*-url-value` qui pointerait dans le vide ne
# fait pas rougir un test d'intégration, elle fait un 404 dans la console d'un
# designer. Le banc collecte donc `console.error`, les `error` de fenêtre et les
# promesses rejetées — dans `sessionStorage`, pour que le relevé survive à une
# navigation complète — et échoue sur le premier.
#
# LE DÉCOR EST SANS GRANT `conceptio`, à dessein : la garde est l'appartenance
# au projet (ISC-844/848), et un grant laissé là masquerait une porte restée
# derrière le grant.
class ConceptionEditorWalkthroughTest < ApplicationSystemTestCase
  # ISC-848 / #1215 — LES DEUX LARGEURS SONT ÉMULÉES, PAS REDIMENSIONNÉES.
  # Chrome headless refuse de descendre sous ~500 px de fenêtre et RECADRE EN
  # SILENCE : on demande 390, on obtient un PNG de 500, et la capture ment sur
  # ce qu'un téléphone voit. L'émulation d'appareil pose la métrique au moteur
  # de rendu, qui l'honore quelle que soit la fenêtre.
  #
  # #1358 — ET LA POSE PASSE PAR `emulate_viewport!`, plus par un
  # `Emulation.setDeviceMetricsOverride` local. L'oracle change au passage, et
  # c'est un gain : ce banc vérifiait `window.innerWidth`, c'est-à-dire le
  # viewport VISUEL — celui qui suit le dézoom et qui, pendant le
  # redimensionnement POSTÉ par Blink, rend encore l'ANCIENNE largeur (#1347).
  # Le helper vérifie `documentElement.clientWidth`, le viewport de MISE EN
  # PAGE, après avoir attendu l'événement `resize`.
  WIDTHS = { desktop: [ 1440, 900 ], mobile: [ 390, 844 ] }.freeze

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.where(user: @user, hub: @hub, interface: "conceptio").destroy_all

    @design = Project.create!(hub: @hub, name: "Jardin-forêt de Bioul", kind: "design",
                              creator: @user, access: "invite_only")
    @design.project_memberships.find_or_create_by!(user: @user)
    @concept = @design.install_tool!(kind: "plan", creator: @user).root_recording
    # Une scène calée : sans dimensions, le moteur d'alertes crie à l'échelle et
    # l'écran raconte autre chose que ce qu'on vient vérifier.
    @concept.recordable.update!(width_m: 40, height_m: 25)

    # Un specimen en palette : « composer » n'a de sens que s'il y a quelque
    # chose à poser dans le patch qu'on vient de tracer.
    @specimen = Recording.compose!(bucket: @design, creator: @user,
                                   recordable: PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier",
                                                               strata: "shrub", status: "validated"),
                                   title: "Cassissier")
  end

  test "de la page de l'outil à l'éditeur : tracer, composer, annoter, versionner, revenir" do
    sign_in_as @user

    # ── 1. La page de l'outil, dans le shell Projecto ────────────────────────
    visit concept_path(@concept)
    arm_console!
    assert_selector "[data-testid=perma-toolbar]"
    assert_selector "[data-testid=open-editor]"
    grab("conception-outil")

    # ── 2. On ouvre l'éditeur DEPUIS elle (ISC-848) ──────────────────────────
    js_click "[data-testid=open-editor]"
    assert_selector "[data-testid=editor-project]", text: "Jardin-forêt de Bioul", wait: SERVER_WAIT
    arm_console!
    assert_equal project_conception_editor_path(@design), URI.parse(page.current_url).path,
      "la porte de l'outil mène à l'éditeur du PROJET, plus à celui de la lentille"
    assert_selector "[data-testid=canvas-tools]"
    grab("conception-editeur")

    # ── 3. Tracer un patch (POST /conception/patches) ────────────────────────
    assert_difference -> { Patch.count }, 1 do
      trace_patch!
      assert_selector "[data-patch-id]", wait: SERVER_WAIT
    end
    arm_console!
    patch_set = Recording.where(recordable_type: "Patch", bucket_id: @design.id).order(:id).last
    # Le tracé revient sur l'éditeur AVEC le patch sélectionné : c'est le panneau
    # du patch qui sert de réponse canonique à toute mutation de composition.
    assert_selector "turbo-frame#cn-selection [data-testid=patch-panel]", wait: SERVER_WAIT

    # ── 4. Composer (POST /conception/patch_items) ───────────────────────────
    assert_difference -> { PatchItem.count }, 1 do
      js_click "[data-testid=rail-add-#{@specimen.recordable.id}]"
      assert_selector "turbo-frame#cn-selection", text: "Cassissier", wait: SERVER_WAIT
    end
    row = PatchItem.order(:id).last
    assert_equal patch_set.id, Recording.find_by(recordable: row).parent_id,
      "la ligne de composition rejoint le patch qu'on vient de tracer"
    grab("conception-editeur-compose")

    # ── 5. Annoter (POST /conception/annotations) ────────────────────────────
    assert_difference -> { Annotation.count }, 1 do
      js_click "[data-testid=tool-comment]"
      click_scene(0.70, 0.35)
      assert_selector "[data-testid=annotation-composer]", visible: true, wait: SERVER_WAIT
      fill("[data-testid=annotation-body-input]", "Le châtaignier irait-il plutôt là ?")
      js_click "[data-testid=annotation-submit]"
      assert_selector "[data-testid=editor-project]", wait: SERVER_WAIT
      wait_for_database!("l'annotation n'a pas atterri") { Annotation.exists? }
    end
    arm_console!
    assert_equal "Le châtaignier irait-il plutôt là ?", Annotation.order(:id).last.body.to_s

    # ── 6. Sauvegarder une version (POST /conception/versions) ───────────────
    assert_difference -> { DesignVersion.count }, 1 do
      js_click "[data-testid=save-version-button]"
      assert_selector "[data-testid=version-composer]", visible: true, wait: SERVER_WAIT
      fill("[data-testid=version-name]", "Avant plantation")
      js_submit "[data-testid=version-submit]"
      wait_for_database!("la version n'a pas atterri") { DesignVersion.exists? }
    end
    arm_console!
    assert_equal "Avant plantation", Recording.where(recordable_type: "DesignVersion").order(:id).last.title

    # ── 7. La SORTIE revient à la page de l'outil (ISC-848) ──────────────────
    js_click "[data-testid=editor-back]"
    assert_selector "[data-testid=perma-toolbar]", wait: SERVER_WAIT
    assert_equal concept_path(@concept), URI.parse(page.current_url).path,
      "le geste de sortie revient à la page de l'outil, jamais dans la lentille"
    assert_selector "[data-testid=open-editor]"

    # ── 8. Et rien n'a crié dans la console ──────────────────────────────────
    assert_empty console_errors,
      "l'éditeur ne doit produire AUCUNE erreur console — une URL déplacée qui " \
      "pointe dans le vide ne se voit que là"
  end

  private

  CONSOLE_KEY = "tn:erreurs-console".freeze

  # Le collecteur, posé dans la page. Il RANGE DANS `sessionStorage` : une
  # navigation complète remplacerait un tableau de `window`, et l'erreur qui
  # nous intéresse le plus est justement celle qui accompagne une navigation.
  # Idempotent par document (`__tnArme`), rejouable après chaque écran.
  def arm_console!
    page.execute_script(<<~JS, CONSOLE_KEY)
      ((cle) => {
        if (window.__tnArme) return
        window.__tnArme = true
        const noter = (message) => {
          const deja = JSON.parse(sessionStorage.getItem(cle) || "[]")
          deja.push(message)
          sessionStorage.setItem(cle, JSON.stringify(deja))
        }
        const brut = console.error.bind(console)
        console.error = (...args) => { noter(args.map(String).join(" ")); brut(...args) }
        window.addEventListener("error", (e) => noter(`window.error: ${e.message} (${e.filename}:${e.lineno})`))
        window.addEventListener("unhandledrejection", (e) => noter(`promesse rejetée : ${e.reason}`))
      })(arguments[0])
    JS
  end

  def console_errors
    Array(page.evaluate_script("JSON.parse(sessionStorage.getItem(#{CONSOLE_KEY.to_json}) || '[]')"))
  end

  # Saisie déterministe par SÉLECTEUR (et non par `find_field`, qui cherche un
  # nom, un id ou un libellé — la zone de texte du composeur d'annotation n'a
  # aucun des trois). Même motif que `js_fill` : la frappe headless perd des
  # caractères, on teste le serveur, pas le clavier.
  # #1350 — LA MÊME ENVELOPPE QUE `js_fill`, puisque c'est le même geste : la
  # capture, le script et la relecture forment un tout que `sur_le_noeud_vivant!`
  # rejoue entier si le nœud meurt entre deux.
  def fill(selector, value)
    sur_le_noeud_vivant!("remplir #{selector}") do
      el = find(selector)
      page.execute_script(
        "arguments[0].value = arguments[1]; " \
        "arguments[0].dispatchEvent(new Event('input', {bubbles: true})); " \
        "arguments[0].dispatchEvent(new Event('change', {bubbles: true}))",
        el, value.to_s
      )
      assert_equal value.to_s, el.value
    end
  end

  # Trois sommets puis « Terminer ». Le bouton du bandeau d'aide plutôt que le
  # clic de fermeture sur le premier sommet : fermer la boucle demande de
  # retomber à moins de 18 px du départ, ce qu'un clic headless n'atteint pas de
  # façon reproductible — et ce n'est pas ce qu'on éprouve ici.
  def trace_patch!
    js_click "[data-testid=tool-patch]"
    [ [ 0.30, 0.30 ], [ 0.55, 0.30 ], [ 0.30, 0.42 ] ].each { |x, y| click_scene(x, y) }
    assert_selector "[data-concept-canvas-target=help]", visible: true, wait: SERVER_WAIT
    # Le bandeau porte deux boutons (Terminer, ✕) : on vise le premier par son
    # libellé. `js_click` plutôt qu'un clic Selenium — motif #1073, le clic
    # headless d'un bouton de panneau se perd par intermittence.
    js_click "[data-concept-canvas-target=help] button", text: I18n.t("conceptio.editor.help.finish")
  end

  # UN POINT POSÉ SUR LA SCÈNE — et il est dispatché, comme tout geste de ce banc.
  #
  # Ni Selenium (`action.move_to(svg, dx, dy).click`) ni CDP
  # (`Input.dispatchMouseEvent`) ne font naître un `pointerdown` sur ce SVG :
  # mesuré le 2026-09-12 avec une sonde en capture sur `document` — zéro
  # événement des deux côtés, sur trois exécutions. C'est le motif que l'en-tête
  # de `conceptio_editor_test.rb` documente depuis T2 (« les clics synthétiques
  # SVG sont exactement le genre d'événements que Selenium perd ») et la raison
  # pour laquelle ce banc-là renonçait à piloter le tracé. `Input.dispatchTouchEvent`
  # (le geste de `conceptio_worksite_placement_test`) passe bien, mais fige le
  # pilote au deuxième appel sur cette page — 10 min sans reprendre la main.
  #
  # On dispatche donc, exactement comme `js_click`, `js_fill` et `js_submit` le
  # font partout ailleurs dans ce banc : le chemin éprouvé est celui du produit
  # (le contrôleur Stimulus, son `requestSubmit`, la requête HTTP, la spine, la
  # base), pas la couche d'entrée du pilote. `onPointerDown` ne lit que `button`,
  # `clientX/Y`, `pointerType` et `target` — jamais `isTrusted` —, donc le
  # gestionnaire exécuté est le vrai, dans son intégralité.
  #
  # La garde qui rend l'oracle honnête : on refuse de dispatcher si
  # `elementFromPoint` ne tombe pas DANS la scène. Un point avalé par un panneau
  # flottant ferait rougir le banc au lieu de prouver un tracé qui n'a pas eu lieu.
  def click_scene(fraction_x, fraction_y)
    page.execute_script(<<~JS, fraction_x, fraction_y)
      ((fx, fy) => {
        const svg = document.querySelector("[data-concept-canvas-target=svg]")
        const r = svg.getBoundingClientRect()
        const x = r.x + r.width * fx, y = r.y + r.height * fy
        const cible = document.elementFromPoint(x, y)
        if (!cible || !svg.contains(cible)) {
          throw new Error(`(${fx}, ${fy}) tombe sur ${cible ? cible.tagName : "rien"}, hors de la scène`)
        }
        cible.dispatchEvent(new PointerEvent("pointerdown", {
          bubbles: true, cancelable: true, composed: true,
          clientX: x, clientY: y, button: 0, buttons: 1, pointerType: "mouse", isPrimary: true
        }))
      })(arguments[0], arguments[1])
    JS
  end

  # La capture, aux deux largeurs, par ÉMULATION et non par redimensionnement —
  # et le banc ÉCHOUE si le moteur n'a pas honoré la largeur demandée : une
  # capture qui ment sur sa largeur est pire que pas de capture (#1215).
  def grab(name)
    folder = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(folder)
    WIDTHS.each do |label, (width, height)|
      # `emulate_viewport!` POSE, ATTEND le `resize`, puis ROUGIT si le moteur
      # n'a pas honoré la largeur demandée — le garde que ce banc écrivait à la
      # main vit dans le socle depuis #1215, avec sa barrière depuis #1347.
      emulate_viewport!(width, height, dpr: 1, mobile: label == :mobile)
      page.save_screenshot(folder.join("#{name}-#{label}.png").to_s)
    end
  ensure
    restore_desktop_window!
  end
end
