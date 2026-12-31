require "application_system_test_case"

# #1192 (ISC-1210/1216/1217) — LES CALQUES DE L'ÉDITEUR, DANS UN VRAI NAVIGATEUR.
#
# Le banc d'intégration (`test/integration/conceptio_layer_preferences_test.rb`)
# prouve ce qui compte — l'état SURVIT, et il arrive rendu par le serveur — en
# lisant le HTML servi, parce qu'un clic Capybara suivi d'un `assert_selector`
# prouverait seulement que le JavaScript a tourné.
#
# Restent trois choses qu'aucun HTML ne peut dire, et qui ont chacune leur
# critère : le geste réel bout en bout (ISC-1210), le NOMBRE de requêtes d'un
# glissement de curseur (ISC-1217), et ce que devient un geste posé SANS RÉSEAU
# (ISC-1216). Celles-là demandent un navigateur.
class ConceptioLayerPreferencesTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.find_or_create_by!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Jardin-forêt système", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording
    # Ancrée : sans emprise géo, pas de calque WalOnMap — donc pas de curseur
    # d'opacité, et la moitié du banc ne dirait rien.
    @concept.recordable.update!(width_m: 40, height_m: 22.5, calibration: { "px_per_m" => 40 },
                                geo: { "anchor" => { "x" => 190_000, "y" => 107_500 },
                                       "grid" => [ [ 100.0, 101.0 ], [ 102.0, 103.0 ] ] })
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @concept,
                                recordable: Patch.new(name: "Verger nourricier",
                                                      vertices: [ [ 0.2, 0.2 ], [ 0.6, 0.2 ], [ 0.6, 0.6 ], [ 0.2, 0.6 ] ]),
                                title: "Verger nourricier")
  end

  # ── ISC-1210 — le défaut signalé par Michael, bout en bout ────────────────

  test "masquer Plantes puis recharger : le calque est toujours masqué" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    attendre_le_canvas!

    masquer_le_calque!("plants")
    assert_no_selector "[data-patch-id='#{@patch.id}']", visible: true
    attendre_la_preference! { |prefs| prefs&.dig("waspa", "plants", "hidden") == true }

    visit project_conception_editor_path(@design)

    assert_selector "[data-testid=waspa-layers]" # la page est bien remontée
    # Rechargée, la scène ne remet pas la visibilité par défaut — c'est LE défaut
    # signalé par Michael le 2026-09-10.
    assert_no_selector "[data-patch-id='#{@patch.id}']", visible: true
    assert_selector "[data-testid=layer-eye-plants].text-loam-300"
  end

  # ── #1322 (ISC-1402/1404) — LE RAIL REND SA LARGEUR AU PLAN ──────────────
  #
  # Ce que l'intégration ne peut pas dire : que le canvas GAGNE réellement les
  # pixels, et que la caméra ne saute pas au passage. Les deux se mesurent dans
  # un navigateur, et nulle part ailleurs.

  test "masquer le rail élargit le plan sans bouger la caméra, et le repli survit au rechargement" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    attendre_le_canvas!

    assert_selector "[data-testid=rail-collapse]"
    width_before = largeur_du_plan
    camera_before = camera

    js_click "[data-testid=rail-collapse]"

    assert_no_selector "[data-testid=waspa-layers]", visible: true
    assert_selector "[data-testid=rail-expand]", visible: true
    assert_operator largeur_du_plan, :>, width_before + 150,
      "le rail fait 240 px, la poignée 28 : le plan doit récupérer la différence"
    assert_equal camera_before, camera,
      "le `viewBox` est fixe et la scène est en coordonnées monde — élargir le cadre ne déplace RIEN"

    attendre_la_preference! { |prefs| prefs&.dig("ui", "rail") == "collapsed" }

    visit project_conception_editor_path(@design)
    attendre_le_canvas!
    assert_no_selector "[data-testid=waspa-layers]", visible: true
    assert_equal "none", page.evaluate_script(
      "getComputedStyle(document.querySelector('[data-testid=waspa-layers]')).display"
    ), "servi replié, pas replié après coup"
  end

  test "la poignée rouvre le rail" do
    @user.merge_view_preference!("conceptio:layers:#{@design.id}", { "ui" => { "rail" => "collapsed" } })
    sign_in_as @user
    visit project_conception_editor_path(@design)
    attendre_le_canvas!

    js_click "[data-testid=rail-expand]"

    assert_selector "[data-testid=waspa-layers]", visible: true
    assert_selector "[data-testid=palette-rail]", visible: true
    attendre_la_preference! { |prefs| prefs&.dig("ui", "rail") == "open" }
  end

  # ── ISC-1402 — le raccourci `[`, et le champ où il ne doit RIEN faire ─────

  test "`[` bascule le rail, mais pas depuis le champ de recherche de la palette" do
    Recording.compose!(bucket: @design, creator: @user,
                       recordable: PaletteItem.new(name: "Ribes nigrum", common_name: "Cassissier",
                                                   strata: "shrub", status: "validated"),
                       title: "Cassissier")
    sign_in_as @user
    visit project_conception_editor_path(@design)
    attendre_le_canvas!

    taper_crochet_sur "body"
    assert_no_selector "[data-testid=waspa-layers]", visible: true

    taper_crochet_sur "body"
    assert_selector "[data-testid=waspa-layers]", visible: true

    # Le piège : `[` est un caractère qu'on TAPE. Dans un champ, il s'écrit — il
    # ne commande rien. (Le champ de recherche n'existe que si la palette a de
    # quoi chercher — d'où le specimen posé ci-dessus.)
    assert_selector "[data-testid=palette-rail-search]"
    taper_crochet_sur "[data-testid=palette-rail-search]"
    assert_selector "[data-testid=waspa-layers]", visible: true
    assert_equal "flex", page.evaluate_script(
      "getComputedStyle(document.querySelector('[data-testid=waspa-layers]')).display"
    ), "un `[` tapé dans un champ est une lettre, pas un raccourci"
  end

  # ── ISC-1217 — un glissement d'opacité n'inonde pas le serveur ────────────

  test "un glissement complet du curseur d'opacité ne fait qu'une écriture" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    attendre_le_canvas!
    assert_selector "[data-testid=geo-opacity-ortho]", visible: :all

    compter_les_ecritures!
    # Un `input` par pixel parcouru : c'est ce qu'émet un vrai glissement de 0 à
    # 100. Sans groupement, ce sont 101 requêtes pour UN geste.
    page.execute_script(<<~JS)
      const curseur = document.querySelector("[data-testid=geo-opacity-ortho]")
      for (let v = 0; v <= 100; v++) {
        curseur.value = v
        curseur.dispatchEvent(new Event("input", { bubbles: true }))
      }
    JS

    attendre_la_preference! { |prefs| prefs&.dig("geo", "ortho", "v") == 100 }
    assert_operator page.evaluate_script("window.__ecrituresPrefs"), :<=, 2,
      "l'écriture est groupée : elle part une fois le geste posé, pas cent fois pendant"
    assert_operator page.evaluate_script("window.__ecrituresPrefs"), :>=, 1,
      "et elle part bel et bien — un compteur à zéro dirait que rien n'est rangé"
  end

  # ── #1224 — QUITTER LA PAGE PENDANT LE SILENCE ───────────────────────────
  #
  # Grouper l'écriture (ISC-1217) ouvre une fenêtre pendant laquelle le geste
  # n'est QUE dans la file du client. Et l'éditeur navigue tout le temps : poser
  # un élément, changer l'équidistance, suivre un lien. Avant #1224, la minuterie
  # mourait avec la page et le geste était perdu — le défaut même que #1192
  # prétendait clore.
  #
  # TOUT TIENT DANS UNE SEULE TÂCHE DU NAVIGATEUR — le geste, la lecture du
  # compteur, l'événement de départ, la relecture du compteur. Aucun temps ne
  # passe entre les quatre : la minuterie de 400 ms ne PEUT pas être celle qui a
  # envoyé l'écriture, et `avant == 0` le dit noir sur blanc. C'est ce qui rend
  # ce banc décisif là où un « je navigue et je regarde la base » ne le serait
  # pas. (`element.click()` plutôt que Selenium : défaut de tuyauterie #1073.)
  #
  # CE QU'IL NE PROUVE PAS : que la requête ARRIVE quand la page disparaît pour
  # de bon. Ça, c'est l'affaire du navigateur (`keepalive`), et c'est mesuré
  # comme non fiable en Chrome headless — voir `## NON testé` de la PR #1224.
  test "quitter la page envoie tout de suite ce qui attendait" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    attendre_le_canvas!

    compter_les_ecritures!
    measure = page.evaluate_script(<<~JS)
      (() => {
        document.querySelector("[data-testid=layer-eye-plants]").click()
        const avant = window.__ecrituresPrefs
        window.dispatchEvent(new Event("pagehide"))
        return { avant: avant, apres: window.__ecrituresPrefs }
      })()
    JS

    assert_equal 0, measure["avant"], "le geste attendait bien le silence — rien n'était parti"
    assert_equal 1, measure["apres"], "et le départ de page vide la file sur-le-champ, sans l'attendre"
    attendre_la_preference! { |prefs| prefs&.dig("waspa", "plants", "hidden") == true }
  end

  # ── #1227 — CE QUI N'EST PAS ARRIVÉ REPART ───────────────────────────────
  #
  # Le banc au-dessus prouve le DÉPART au `pagehide`. Il ne prouve pas l'ARRIVÉE,
  # et l'arrivée manque une fois sur deux et demie : mesuré sur ce dépôt, 10
  # départs au déchargement, **6** `PATCH` reçus (base et `log/test.log`
  # d'accord). `keepalive` est une promesse, pas un accusé de réception.
  #
  # Ce banc-ci ne joue donc pas aux dés : il fait AVALER l'envoi par le réseau —
  # exactement ce que le déchargement fait perdre, mais à coup sûr — puis
  # recharge et regarde LA BASE. Contre le magasin d'avant #1227, il ne peut que
  # rougir : rien n'y survivait au départ de la page.
  test "un envoi que le réseau avale repart au chargement suivant" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    attendre_le_canvas!

    avaler_les_ecritures!
    masquer_le_calque!("plants")

    # Rien n'est arrivé au serveur — et la file persistante, elle, tient le geste.
    assert_nil @user.reload.view_preference("conceptio:layers:#{@design.id}"),
      "c'est bien un envoi PERDU qu'on mesure"
    assert_includes en_file.to_s, "plants", "la file garde ce que le serveur doit encore"

    # Un vrai chargement de page : la minuterie est morte, la requête aussi, et
    # personne ne refait le geste.
    visit project_conception_editor_path(@design)
    attendre_le_canvas!

    attendre_la_preference! { |prefs| prefs&.dig("waspa", "plants", "hidden") == true }
    attendre_en_base!("la file ne s'est jamais vidée : elle rejouerait sans fin") { en_file.nil? }
  end

  # ── #1227 — UNE FILE REJOUÉE NE RESSUSCITE RIEN ──────────────────────────
  #
  # Le danger d'une file qui survit à la page : rejouer un réglage que la
  # personne a changé entre-temps ailleurs — autre onglet, autre machine. La
  # règle est un trois-voies à la FEUILLE : on n'écrit que là où le serveur tient
  # encore la valeur sur laquelle le geste a été posé.
  #
  # Le banc pose donc DEUX yeux dans la même file et n'en bouge qu'un côté
  # serveur : celui-là doit rester au serveur, l'autre doit bien être rejoué —
  # sans quoi la règle serait « on abandonne tout », ce qui passerait ce banc
  # pour une mauvaise raison.
  test "un rejeu n'écrase pas un réglage changé entre-temps ailleurs" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    attendre_le_canvas!

    avaler_les_ecritures!
    masquer_le_calque!("plants")
    masquer_le_calque!("water")
    assert_nil @user.reload.view_preference("conceptio:layers:#{@design.id}")

    # Entre-temps, d'un autre onglet ou d'une autre machine : l'œil des plantes
    # est rouvert. Le serveur tient donc `false` là où la file, elle, a été
    # posée sur du vide.
    ConceptioLayerPreferences.merge!(user: @user, design_id: @design.id,
                                     patch: { "waspa" => { "plants" => { "hidden" => false } } })

    visit project_conception_editor_path(@design)
    attendre_le_canvas!

    # « water », que personne n'a touché ailleurs, est bien rejoué.
    attendre_la_preference! { |prefs| prefs&.dig("waspa", "water", "hidden") == true }
    attendre_en_base!("la file ne s'est jamais vidée") { en_file.nil? }
    # « plants » garde la valeur du serveur : le rejeu ne l'a pas ressuscité.
    assert_equal false, @user.reload.view_preference("conceptio:layers:#{@design.id}").dig("waspa", "plants", "hidden"),
      "un réglage changé ailleurs gagne contre une file rejouée"
  end

  # ── ISC-1216 — hors ligne, rien ne casse ─────────────────────────────────

  test "hors ligne le geste reste effectif, sans erreur visible, et se rejoue au retour du réseau" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    attendre_le_canvas!

    # Réseau coupé : `fetch` échoue comme il le fait sur le terrain. On compte
    # aussi les croquis en file, pour prouver qu'un œil fermé n'y entre pas.
    page.execute_script(<<~JS)
      window.__erreurs = []
      window.addEventListener("error", (e) => window.__erreurs.push(String(e.message)))
      window.__reseau = false
      window.__vraiFetch = window.fetch
      window.fetch = function (...args) {
        if (!window.__reseau) return Promise.reject(new TypeError("Failed to fetch"))
        return window.__vraiFetch.apply(this, args)
      }
    JS

    masquer_le_calque!("plants")

    # Hors ligne, le geste reste effectif sur l'appareil.
    assert_no_selector "[data-patch-id='#{@patch.id}']", visible: true
    assert_empty page.evaluate_script("window.__erreurs"), "et il ne fait pas d'erreur visible"
    assert_equal 0, @design.recordings.where(recordable_type: "SketchLayer").count,
      "aucune entrée fantôme dans la file de synchro : un œil fermé n'est pas un trait"
    mirror = page.evaluate_script("window.localStorage.getItem('conceptio:layers:#{@design.id}')")
    assert_includes mirror.to_s, "plants", "le miroir local garde le geste pour cet appareil"
    assert_nil @user.reload.view_preference("conceptio:layers:#{@design.id}"),
      "et rien n'est arrivé au serveur — c'est bien le cas hors ligne qu'on mesure"

    # Retour du réseau : l'événement `online` rejoue ce qui attendait.
    page.execute_script('window.__reseau = true; window.dispatchEvent(new Event("online"))')
    attendre_la_preference! { |prefs| prefs&.dig("waspa", "plants", "hidden") == true }
  end

  private

  # ── LE CANVAS EST-IL MONTÉ ? ──────────────────────────────────────────────
  #
  # Les boutons du rail sont RENDUS PAR LE SERVEUR : `find` les trouve bien avant
  # que Stimulus n'ait connecté `concept-canvas`, et un clic arrivé dans cette
  # fenêtre ne fait strictement rien — pas d'erreur, pas de trace, juste un banc
  # rouge qui accuse l'application (mesuré ici : l'oeil de « Plantes » cliqué trop
  # tôt, le patch toujours visible 20 s plus tard).
  #
  # On attend donc l'INSTANCE du contrôleur, pas un élément du DOM. `~=` et non
  # `=` : `data-controller` porte une LISTE de mots et l'éditeur en porte deux
  # depuis #752 — c'est la faute que #1190 a passé une nuit à débusquer.
  #
  # Rejouer le clic aurait été le mauvais remède : ce geste-ci est une BASCULE,
  # le rejouer rallumerait ce qu'on vient d'éteindre.
  def attendre_le_canvas!(timeout: ATTENTE_SERVEUR)
    attendre_en_base!("le contrôleur `concept-canvas` ne s'est jamais connecté", timeout: timeout) do
      page.evaluate_script(<<~JS)
        (() => {
          const el = document.querySelector("[data-controller~='concept-canvas']")
          return !!(el && window.Stimulus &&
                    window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas"))
        })()
      JS
    end
  end

  # ── #1073 — LE CLIC SELENIUM N'ARRIVE PAS SUR CET ŒIL, ET C'EST MESURÉ ────
  #
  # Sonde posée sur ce banc, contrôleur connecté et cible non recouverte :
  # `element.click()` bascule le calque (`<g data-layer="plants">` passe à
  # `display: none`, l'œil à `text-loam-300`) ; le `find(…).click` de Selenium
  # qui suit, sur le MÊME bouton, ne change rien du tout — ni classe, ni style,
  # ni erreur JS. C'est le défaut de tuyauterie que #1073 a nommé et que ce dépôt
  # n'essaie plus de contourner banc par banc.
  #
  # `js_click` est LA parade du dépôt, et elle reste honnête : elle refuse de
  # cliquer ce qu'une personne ne pourrait pas atteindre (hors écran, recouvert).
  # Rejouer le clic aurait été le mauvais remède de toute façon — ce geste est une
  # BASCULE, le rejouer rallumerait ce qu'on vient d'éteindre.
  def masquer_le_calque!(key)
    js_click "[data-testid=layer-eye-#{key}]"
    assert_selector "[data-testid=layer-eye-#{key}].text-loam-300"
  end

  # ── #1224 — LE COMPTEUR COMPTAIT UNE URL QUI N'EXISTE PAS ─────────────────
  #
  # Il filtrait sur `/conceptio/layer_preferences`. La route s'appelle
  # `/conception/layer_preferences` : le préfixe est celui du NAMESPACE serveur
  # (`Conception::LayerPreferencesController`), pas celui de l'interface
  # (« conceptio »). Aucune requête ne portait donc jamais cette chaîne, le
  # compteur restait à zéro quoi qu'il arrive — et c'est tout le paradoxe de
  # #1224 : la préférence atterrissait bien en base pendant que le compteur
  # jurait que rien n'était parti. La borne HAUTE (`<= 2`), elle, passait
  # trivialement : ISC-1217 n'était pas prouvé, il était seulement affirmé.
  #
  # L'URL n'est plus recopiée à la main : elle vient de l'helper de route, donc
  # un renommage casse le banc au lieu de le rendre muet.
  def compter_les_ecritures!
    page.execute_script(<<~JS)
      window.__ecrituresPrefs = 0
      const chemin = #{conception_layer_preferences_path.to_json}
      const original = window.fetch
      window.fetch = function (url, ...reste) {
        if (String(url).includes(chemin)) window.__ecrituresPrefs += 1
        return original.call(this, url, ...reste)
      }
    JS
  end

  # #1227 — LE RÉSEAU AVALE L'ÉCRITURE, À COUP SÛR.
  #
  # C'est la version déterministe de ce que le déchargement de page fait perdre
  # quatre fois sur dix : la requête part, elle n'arrive pas. Le magasin ne voit
  # aucune différence entre les deux — un `fetch` qui n'aboutit pas.
  def avaler_les_ecritures!
    page.execute_script(<<~JS)
      const chemin = #{conception_layer_preferences_path.to_json}
      const original = window.fetch
      window.fetch = function (url, ...reste) {
        if (String(url).includes(chemin)) return Promise.reject(new TypeError("Failed to fetch"))
        return original.call(this, url, ...reste)
      }
    JS
  end

  # Ce que la file persistante tient encore : `nil` quand le serveur a tout
  # acquitté. C'est l'état lisible du dehors de la garantie de #1227.
  def en_file
    page.evaluate_script("window.localStorage.getItem('conceptio:sortie:#{@design.id}')")
  end

  # L'écriture est GROUPÉE : il n'y a donc rien à attendre à l'écran (la page est
  # déjà peinte au geste). La base est le seul oracle honnête — même raison que
  # `attendre_en_base!`, dont ceci est la forme lisant une préférence.
  # #1322 — la largeur RÉELLE du plan à l'écran, et la caméra du contrôleur.
  # Deux mesures, pas deux impressions : la première dit que les pixels sont
  # rendus au plan, la seconde qu'ils le sont sans rien déplacer.
  def largeur_du_plan
    page.evaluate_script(
      "document.querySelector('[data-concept-canvas-target=svg]').getBoundingClientRect().width"
    ).to_f
  end

  def camera
    page.evaluate_script(<<~JS)
      (() => {
        const el = document.querySelector("[data-controller~='concept-canvas']")
        const c = window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas")
        return JSON.stringify(c.cam)
      })()
    JS
  end

  # Le raccourci se joue en `keydown` sur la CIBLE voulue — c'est précisément la
  # cible qui décide (le garde-fou de `onKey` lit `e.target`), donc l'envoyer
  # ailleurs ne prouverait rien.
  def taper_crochet_sur(selector)
    page.execute_script(<<~JS)
      document.querySelector(#{selector.to_json})
        .dispatchEvent(new KeyboardEvent("keydown", { key: "[", bubbles: true }))
    JS
  end

  def attendre_la_preference!(&condition)
    attendre_en_base!("la préférence de calques n'a pas atterri") do
      prefs = @user.reload.view_preference("conceptio:layers:#{@design.id}")
      condition.call(prefs) ? prefs : nil
    end
  end
end
