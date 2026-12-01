require "application_system_test_case"

# #751 — LE MODE OFFLINE, DANS UN VRAI NAVIGATEUR ET AVEC LE RÉSEAU VRAIMENT
# COUPÉ.
#
# La séquence que l'issue demande de prouver est celle-ci, et elle se joue en
# entier ici : activer le mode → couper le réseau (CDP
# `Network.emulateNetworkConditions`, ce que fait le mode avion d'un iPad du
# point de vue de la page) → recharger → dessiner → créer un calque → rétablir
# le réseau → VÉRIFIER EN BASE que le calque et ses traits sont arrivés.
#
# ── POURQUOI LE GESTE DE DESSIN PASSE PAR LE CONTRÔLEUR ET NON PAR LA SOURIS ──
#
# `conceptio_sketch_test.rb` le dit déjà et la mesure n'a pas changé : les
# événements pointeur synthétiques sur un SVG sont le motif de perte documenté
# du banc — le trait part une fois sur trois et l'échec n'apprend rien. On
# entre donc par la porte que le stylet emprunte une ligne plus bas
# (`finishStroke`), ce qui exerce TOUT le chemin qui nous intéresse :
# `ensureActiveSketchLayer` → `createLocalSketchLayer` → `scheduleSketchSave` →
# `saveSketchLayer` → miroir IndexedDB → file → rejeu. Ce qui n'est pas exercé,
# c'est la conversion pixel→coordonnée, qui n'a rien à voir avec l'offline et
# que le banc croquis couvre déjà.
class ConceptioOfflineTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, hub: @hub, interface: "conceptio")

    @design = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording
  end

  # LE NAVIGATEUR EST PARTAGÉ ENTRE LES TESTS, ET LE MODE OFFLINE EST FAIT POUR
  # SURVIVRE. C'est même tout son intérêt : caches, service worker, IndexedDB et
  # localStorage traversent un rechargement — donc aussi la frontière entre deux
  # bancs. Sans ce nettoyage, le premier banc qui coupe le réseau laisse le
  # suivant sans connexion (mesuré : `sign_in_as` échouait sur le formulaire) et
  # le banc « rien n'a changé en ligne » n'aurait plus rien à prouver.
  teardown do
    retablir_le_reseau!
    purger_le_stockage_offline!
  rescue StandardError
    nil # un navigateur déjà refermé n'a plus rien à purger
  end

  # ON PURGE LES CACHES, ON NE DÉSINSTALLE PAS LE WORKER.
  # Le désinstaller forçait sa réinstallation complète au banc suivant — une
  # opération lente et concurrente qui rendait le premier pré-chargement muet
  # une fois sur trois sous charge. Ce n'est pas ce qu'on veut mesurer, et ce
  # n'est pas la réalité : sur un iPad, le worker RESTE. Ce qui doit disparaître
  # entre deux bancs, c'est le CACHE — et sans cache, le worker ne s'interpose
  # sur rien (`hasOfflineCaches`), ce qui est précisément l'invariant de
  # non-régression que le banc « online untouched » vérifie.
  def purger_le_stockage_offline!
    return unless page.current_url.to_s.start_with?("http")
    page.driver.browser.execute_async_script(<<~JS)
      const done = arguments[arguments.length - 1]
      ;(async () => {
        try {
          if (window.caches) { const names = await caches.keys(); await Promise.all(names.map((k) => caches.delete(k))) }
          const el = document.querySelector('[data-controller~="concept-canvas"]')
          const c = el && window.Stimulus && window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas")
          if (c && c.lib) await c.lib.OfflineStore.clearFor(c.conceptIdValue)
          localStorage.clear()
        } catch (e) { /* rien à purger */ }
        done(true)
      })()
    JS
  end

  # Le réseau du CONTEXTE NAVIGATEUR, service worker compris — c'est bien la
  # coupure entière, pas un `fetch` mocké.
  def couper_le_reseau!
    page.driver.browser.network_conditions = { offline: true, latency: 0, throughput: 0 }
  end

  def retablir_le_reseau!
    page.driver.browser.network_conditions = { offline: false, latency: 0, throughput: -1 }
  end

  # #1190 (ISC-1195) — COUPER LE SEUL MODULE OFFLINE, et rien d'autre. On le
  # bloque au RÉSEAU plutôt qu'en bouchonnant le JS : c'est la panne réelle
  # qu'on veut jouer — un asset absent, un bloqueur de contenu, un CDN
  # injoignable — et elle fait échouer l'import dynamique exactement comme en
  # production.
  def bloquer_le_module_offline!
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: [ "*conceptio_offline*" ])
  end

  def debloquer_le_module_offline!
    page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: [])
  rescue StandardError
    nil # navigateur déjà refermé
  end

  def controleur_pret!
    attendre_en_base!("le contrôleur du canvas n'a jamais démarré") do
      page.evaluate_script(<<~JS)
        (() => { const el = document.querySelector('[data-controller~="concept-canvas"]')
          return !!(el && window.Stimulus && window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas")) })()
      JS
    end
  end

  # Un trait, par la porte du stylet.
  def dessiner!(points = [ [ 400, 300, 0.5 ], [ 700, 380, 0.6 ], [ 900, 500, 0.5 ] ])
    page.execute_script(<<~JS, points)
      const points = arguments[0]
      const el = document.querySelector('[data-controller~="concept-canvas"]')
      const c = window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas")
      c.setTool(null, "draw")
      c.sketchDrawing = { points }
      c.finishStroke()
    JS
  end

  def mode_offline_pret!
    cliquer_volatil!("[data-testid=offline-toggle]")
    attendre_en_base!("le pré-chargement n'a jamais rendu son verdict") do
      page.evaluate_script(<<~JS)
        (() => { const el = document.querySelector('[data-controller~="concept-canvas"]')
          const c = window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas")
          return !!(c && c.offline && c.offline.active && c.offline.preloading === false) })()
      JS
    end
  end

  # ── #1190 (ISC-1194/1195) — LE MODE OFFLINE EST UNE OPTION, L'ÉDITEUR NON ──
  #
  # `conceptio_offline` est pinné `preload: false` et chargé en import DYNAMIQUE
  # depuis le montage du canvas. Un import dynamique qui lève pendant `connect()`
  # est la façon la plus discrète de tuer un contrôleur Stimulus : rien dans le
  # log serveur, rien à l'écran, juste un éditeur mort — et c'était la première
  # hypothèse de #1190 (fausse, mais la règle, elle, doit être gardée). On coupe
  # donc le module au réseau et on exige que le plan se dessine quand même.
  test "the canvas starts even when the offline module cannot be loaded" do
    bloquer_le_module_offline!
    sign_in_as @user
    visit project_conception_editor_path(@design)
    controleur_pret!

    # Le module a VRAIMENT manqué : `lib` vaut `null` — et non `undefined`, qui
    # dirait seulement que `setupOffline` n'a pas encore atteint son import.
    attendre_en_base!("le module offline s'est chargé malgré le blocage") do
      page.evaluate_script(<<~JS)
        (() => { const el = document.querySelector('[data-controller~="concept-canvas"]')
          const c = el && window.Stimulus && window.Stimulus.getControllerForElementAndIdentifier(el, "concept-canvas")
          return !!c && c.lib === null })()
      JS
    end

    # Et l'éditeur est ENTIER : les outils, le crayon, le panneau des croquis.
    assert_selector "[data-testid=canvas-tools]"
    assert_selector "[data-testid=tool-draw]"
    assert_selector "[data-testid=sketch-panel]"
  ensure
    debloquer_le_module_offline!
  end

  test "activating offline mode preloads the plan and focuses the UI on the pencil" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    controleur_pret!

    assert_selector "[data-testid=offline-toggle]"
    assert_selector "[data-testid=editor-project]", text: "Les Griants"
    assert_selector "[data-testid=waspa-layers]", visible: true

    cliquer_volatil!("[data-testid=offline-toggle]")

    # La jauge dit ce qu'elle fait — et elle le dit AVANT d'avoir fini.
    assert_selector "[data-testid=offline-gauge]", visible: true
    assert_selector "[data-testid=offline-gauge-label]", text: /préparé/i

    # Le mode focus : le chrome et le rail s'effacent, les outils qui écriraient
    # une donnée non synchronisable aussi.
    assert_no_selector "[data-testid=editor-project]", visible: true
    assert_no_selector "[data-testid=waspa-layers]", visible: true
    assert_no_selector "[data-testid=data-layers-panel]", visible: true
    assert_no_selector "[data-testid=annotations-button]", visible: true
    assert_no_selector "[data-testid=tool-patch]", visible: true
    assert_no_selector "[data-testid=tool-animal]", visible: true
    # Ce qui reste : le plan, le crayon, les calques de dessin.
    assert_selector "[data-testid=tool-draw]", visible: true
    assert_selector "[data-testid=sketch-panel]", visible: true
    assert_selector "[data-testid=canvas-zoom]", visible: true

    screenshot_responsive("offline-focus")
  end

  test "the plan reloads from cache with no network, the pencil writes, and the sync lands in the database" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    controleur_pret!
    mode_offline_pret!

    # ── Réseau coupé, rechargement complet ────────────────────────────────
    couper_le_reseau!
    page.execute_script("window.location.reload()")
    controleur_pret!
    assert_selector "[data-testid=canvas-tools]", visible: true, wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=editor-project]", visible: true # le focus a survécu au kill

    assert_equal false, page.evaluate_script("navigator.onLine"), "le contexte navigateur est bien hors ligne"

    # ── On dessine : un calque naît en local, ses traits avec ─────────────
    dessiner!
    assert_selector "[data-sketch-layer^='local-'] path", wait: ATTENTE_SERVEUR
    assert_selector "[data-sketch-panel] [data-sketch-row][data-layer-id^='local-']", visible: :all
    assert_equal 0, SketchLayer.count, "hors ligne, rien n'a pu partir au serveur"

    # ── Le réseau revient : la file rejoue ───────────────────────────────
    retablir_le_reseau!
    page.execute_script("window.dispatchEvent(new Event('online'))")

    layer = attendre_en_base!("le calque né hors ligne n'est jamais arrivé au serveur", timeout: 30) do
      SketchLayer.where.not(client_uid: nil).first
    end
    assert_equal @concept.id, Recording.find_by(recordable: layer).parent_id
    assert_eventually 1, timeout: 30 do
      SketchLayer.where.not(client_uid: nil).first&.reload&.strokes&.size
    end
    assert_equal @concept.id, Recording.find_by(recordable: layer).parent_id,
                 "le calque synchronisé est un enfant spine du Concept, comme tous les autres"
  end

  test "leaving offline mode with unsynced work is refused, and the warning says how much" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    controleur_pret!
    mode_offline_pret!

    couper_le_reseau!
    dessiner!
    assert_selector "[data-sketch-layer^='local-'] path", wait: ATTENTE_SERVEUR

    cliquer_volatil!("[data-testid=offline-toggle]")
    assert_selector "[data-testid=live-toast]", text: /synchronis/i
    # Le mode NE S'EST PAS éteint : sortir aurait perdu le travail.
    assert_no_selector "[data-testid=editor-project]", visible: true
    retablir_le_reseau!
  end

  test "online behaviour is untouched when offline mode was never activated" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    controleur_pret!

    # Aucun cache offline n'existe : le service worker ne s'interpose pas, et le
    # dessin part au serveur par le chemin d'hier.
    dessiner!
    layer = attendre_en_base!("le dessin en ligne n'est pas arrivé au serveur") { SketchLayer.first }
    assert_nil layer.client_uid, "un calque créé en ligne n'a pas d'UUID client"
    assert_eventually 1 do
      SketchLayer.first&.reload&.strokes&.size
    end
    assert_selector "[data-testid=editor-project]", text: "Les Griants", visible: true
  end
end
