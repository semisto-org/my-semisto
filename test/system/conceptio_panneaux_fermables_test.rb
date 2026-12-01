require "application_system_test_case"

# ── #1193 — TOUT PANNEAU QUI RECOUVRE LE PLAN SE FERME (au navigateur) ──────
#
# « Ce qui est gênant en tant qu'utilisateur, c'est de ne pas pouvoir fermer ces
# panneaux » (Michael, 2026-09-10). Le défaut était RÉEL et se lit dans le code
# d'avant : les huit écritures du cadre `cn-selection` étaient toutes des
# `frameTarget.src = …`, aucune ne le vidait, et `deselect()` n'y touchait pas —
# si bien que le panneau de sélection occupait 320 px du plan jusqu'au
# RECHARGEMENT DE LA PAGE. Le premier test ci-dessous échoue sur `main`.
#
# La garde de forme — « aucune carte ne recouvre le plan sans se déclarer
# panneau » — est ailleurs, dans
# `test/integration/conceptio_panneaux_fermables_test.rb` : elle n'a pas besoin
# d'un navigateur et tombe sur le neuvième panneau. Ici on prouve les GESTES.
class ConceptioPanneauxFermablesTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "conceptio", hub: @hub)

    @design = Project.create!(hub: @hub, name: "Jardin-forêt système", kind: "design", creator: @user)
    @design.project_memberships.create!(user: @user)
    @concept = @design.install_tool!(kind: "plan", name: "Plan", creator: @user).root_recording
    @patch = Recording.compose!(bucket: @design, creator: @user, parent: @concept,
                                recordable: Patch.new(name: "Verger nourricier",
                                                      vertices: [ [ 0.2, 0.2 ], [ 0.6, 0.2 ], [ 0.6, 0.6 ], [ 0.2, 0.6 ] ]),
                                title: "Verger nourricier")
  end

  # ── ISC-1220 + ISC-1221 : LE DÉFAUT DE L'ISSUE ────────────────────────────
  #
  # Ce test est la démonstration. Sur `main`, le halo de sélection part et le
  # panneau RESTE : c'est très exactement ce que Michael a rencontré.
  test "cliquer le plan à côté ferme le panneau de sélection et rend ses 320 px (ISC-1220/1221)" do
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)
    assert_selector "[data-testid=patch-panel]"
    assert_selector "[data-testid=selection-panel]", visible: true

    cliquer_le_plan_a_cote!

    assert_no_selector "[data-testid=patch-panel]"
    assert_no_selector "[data-testid=selection-panel]", visible: true
    assert_empty page.evaluate_script("document.querySelector('turbo-frame#cn-selection').innerHTML.trim()"),
                 "le cadre de sélection doit être VIDE : c'est lui qui fait disparaître la carte"
  end

  # Fermer puis rouvrir LE MÊME élément : le piège de Turbo (réécrire la même
  # `src` n'est pas un changement, donc pas un chargement).
  test "le panneau revient quand on re-sélectionne le même patch" do
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)
    assert_selector "[data-testid=patch-panel]"

    js_click "[data-testid=close-selection]"
    assert_no_selector "[data-testid=patch-panel]"

    # Re-sélectionner le MÊME patch : c'est là que le piège se referme si l'on
    # se contente de vider le cadre sans retirer sa `src` (Turbo ignore une
    # `src` réécrite à l'identique, et le panneau ne reviendrait jamais).
    visit project_conception_editor_path(@design, selected: @patch.id)
    assert_selector "[data-testid=patch-panel]"
  end

  # ── ISC-1218 : LA CROIX, SUR TOUS LES TIROIRS, SANS EN CITER UN SEUL ──────
  #
  # La boucle DÉCOUVRE les tiroirs dans la page (« un `<details>` qui contient un
  # panneau déclaré ») au lieu de les nommer : le neuvième tiroir entrera tout
  # seul dans ce test le jour où quelqu'un l'ajoutera.
  test "chaque tiroir de la bande basse s'ouvre et se referme par sa croix (ISC-1218)" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    assert_selector "[data-testid=canvas-tools]"

    tiroirs = page.evaluate_script(<<~JS)
      [ ...document.querySelectorAll("details:has([data-canvas-panel])") ]
        .map((d) => d.dataset.testid)
        .filter(Boolean)
    JS
    assert_operator tiroirs.size, :>=, 3, "les tiroirs de la bande basse ont disparu de la page"

    tiroirs.each do |testid|
      tiroir = "[data-testid=#{testid}]"
      ouvrir_le_tiroir! tiroir
      croix = "#{tiroir} [data-panel-close]"
      assert_selector croix, visible: true, wait: ATTENTE_SERVEUR

      js_click croix
      assert has_no_selector?("#{tiroir}[open]", visible: :all, wait: ATTENTE_SERVEUR),
             "la croix du tiroir #{testid} ne l'a pas refermé (#1193, ISC-1218)"
    end
  end

  # ── ISC-1219 : ÉCHAP ────────────────────────────────────────────────────────
  test "Échap ferme le panneau de sélection (ISC-1219)" do
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)
    assert_selector "[data-testid=patch-panel]"

    frapper_au_document!("Escape")
    assert_no_selector "[data-testid=patch-panel]"
    assert_no_selector "[data-testid=selection-panel]", visible: true
  end

  test "Échap ferme un tiroir de la bande basse (ISC-1219)" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    ouvrir_le_tiroir! "[data-testid=view-settings]"

    frapper_au_document!("Escape")
    assert has_no_selector?("[data-testid=view-settings][open]", visible: :all, wait: ATTENTE_SERVEUR),
           "Échap doit refermer le tiroir ouvert (#1193, ISC-1219)"
  end

  # ── ISC-1225 : RIEN NE RÉGRESSE CÔTÉ CLAVIER ──────────────────────────────
  #
  # Échap DANS un champ ne ferme pas le panneau qu'on est en train de remplir —
  # le garde-fou `INPUT|TEXTAREA|SELECT` du haut de `onKey` est ce qui sépare
  # « fermable » de « fermé dans le dos de l'utilisateur ».
  test "Échap dans un champ du panneau ne ferme rien (ISC-1225)" do
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)
    assert_selector "[data-testid=patch-name-input]"

    champ = find("[data-testid=patch-name-input]")
    champ.click
    champ.send_keys(:escape)

    assert page.has_selector?("[data-testid=patch-panel]"),
           "Échap dans un champ de saisie ne doit PAS fermer le panneau"
  end

  test "les raccourcis d'outil gardent leur comportement (ISC-1225)" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    # L'outil Sélection PEINT : c'est la preuve que le contrôleur a démarré.
    assert_selector "[data-testid=tool-select].bg-brand-600"

    # « D » arme le Crayon : sa barre recouvre le plan, donc elle se ferme.
    frapper_au_document!("d")
    assert_selector "[data-testid=sketch-bar]", visible: true
    js_click "[data-testid=close-sketch-bar]"
    assert_no_selector "[data-testid=sketch-bar]", visible: true
    # Fermer la barre rend aussi l'outil Sélection : une barre qu'on referme et
    # que le geste suivant rouvrirait ne serait pas refermée.
    assert_selector "[data-testid=tool-select].bg-brand-600"

    # « P » arme le tracé de patch : l'aide au tracé porte la même croix.
    frapper_au_document!("p")
    assert_selector "[data-concept-canvas-target=help]", visible: true
    js_click "[data-testid=close-draw-help]"
    assert_no_selector "[data-concept-canvas-target=help]", visible: true

    # « V » rend l'outil Sélection : le raccourci d'origine n'a pas bougé.
    frapper_au_document!("d")
    assert_selector "[data-testid=tool-draw].bg-brand-600"
    frapper_au_document!("v")
    assert_selector "[data-testid=tool-select].bg-brand-600"
  end

  # ── ISC-1223 : UN SEUL TIROIR À LA FOIS ───────────────────────────────────
  test "ouvrir un tiroir referme le précédent (ISC-1223)" do
    sign_in_as @user
    visit project_conception_editor_path(@design)

    ouvrir_le_tiroir! "[data-testid=data-layers-panel]"
    ouvrir_le_tiroir! "[data-testid=sketch-panel]"

    assert has_no_selector?("[data-testid=data-layers-panel][open]", visible: :all, wait: ATTENTE_SERVEUR),
           "« Croquis » doit refermer « Calques de données » — ils s'empilaient et se recouvraient"
  end

  # ── ISC-1224 : LE PLAN REPREND LA MAIN ────────────────────────────────────
  test "un clic sur le plan referme les tiroirs de la bande basse (ISC-1224)" do
    sign_in_as @user
    visit project_conception_editor_path(@design)
    ouvrir_le_tiroir! "[data-testid=sketch-panel]"

    cliquer_le_plan_a_cote!

    assert has_no_selector?("[data-testid=sketch-panel][open]", visible: :all, wait: ATTENTE_SERVEUR),
           "un panneau ouvert ne survit pas au geste suivant sur le plan"
  end

  # ── ISC-1222 : FERMER NE DÉTRUIT RIEN ─────────────────────────────────────
  #
  # Le comportement retenu est « ENREGISTRER AVANT DE FERMER » : la croix rend le
  # focus, le champ part au serveur (`onchange` → `requestSubmit`), et la réponse
  # en vol ne rouvre pas le panneau dans le dos de l'utilisateur (drapeau
  # `data-closed` du cadre).
  test "fermer le panneau enregistre la saisie en cours (ISC-1222)" do
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)
    assert_selector "[data-testid=patch-name-input]"

    # De VRAIES frappes, et le focus reste dans le champ : c'est exactement la
    # situation de l'ISC — une saisie non encore enregistrée au moment où l'on
    # ferme. `js_fill` ne conviendrait pas ici, son `change` synthétique
    # enregistrerait AVANT la fermeture et le banc ne prouverait plus rien.
    champ = find("[data-testid=patch-name-input]")
    champ.set("Verger des poires tapées")
    assert_equal "Verger des poires tapées", champ.value,
                 "la frappe s'est perdue avant même la fermeture : le banc ne prouverait rien"
    assert_equal "Verger nourricier", @patch.reload.recordable.name,
                 "rien ne doit être enregistré tant qu'on est dans le champ"

    js_click "[data-testid=close-selection]"

    assert page.has_no_selector?("[data-testid=patch-panel]"), "la croix ferme le panneau"
    attendre_en_base!("le nom saisi n'a pas été enregistré avant la fermeture") do
      @patch.reload.recordable.name == "Verger des poires tapées"
    end
    assert page.has_no_selector?("[data-testid=patch-panel]"),
           "la réponse de l'enregistrement ne doit pas rouvrir le panneau fermé"
  end

  # ── ISC-1226 : LE GESTE EST DIT ───────────────────────────────────────────
  test "la croix annonce son nom accessible et le raccourci (ISC-1226)" do
    sign_in_as @user
    visit project_conception_editor_path(@design, selected: @patch.id)

    croix = find("[data-testid=close-selection]", visible: :all)
    libelle = I18n.t("conceptio.editor.panels.close")
    assert_equal libelle, croix["aria-label"]
    assert_equal libelle, croix["title"]
    assert_match(/Échap/, libelle, "le libellé doit DIRE le raccourci — un geste qu'on ne devine pas n'existe pas")
  end

  private
    # ⚠️ FRAPPE DISPATCHÉE, et c'est un fait MESURÉ de ce banc, pas un confort :
    # sous ce pilote Selenium headless, la touche n'atteint pas le document de
    # façon fiable quand le focus est sur un élément non éditable. Sondé le
    # 2026-09-12 sur CET écran — `find("body").send_keys("d")` : `activeElement`
    # vaut BODY avant comme après, l'outil reste « select » et la barre du
    # Crayon garde sa classe `hidden` ; et deux passes de suite ont rendu deux
    # verdicts opposés sur `send_keys(:escape)`, ce qui est pire qu'un rouge.
    # Le constat est déjà au dossier : `shortcut_focus_composer_test` le mesure
    # depuis 2026 (« la keymap entière est hors de portée de ce pilote ») et
    # dispatche pour la même raison.
    #
    # L'événement entre par LA MÊME PORTE que le vrai — le
    # `window.addEventListener("keydown")` posé dans `connect()` — et tout ce
    # qui nous appartient est exercé : le garde-fou de saisie, la chaîne de
    # priorité d'Échap, `dismissPanels`, `setTool` et le repeint. Seule la
    # livraison de la touche par Chrome ne l'est pas, et elle ne nous appartient
    # pas. La frappe RÉELLE reste couverte là où elle porte : le banc « Échap
    # dans un champ » ci-dessus tape dans un `<input>`, élément éditable auquel
    # Chrome livre bien les touches.
    def frapper_au_document!(touche)
      page.execute_script(<<~JS, touche)
        document.body.dispatchEvent(new KeyboardEvent("keydown", { key: arguments[0], bubbles: true }))
      JS
    end

    # Un geste de pointeur SUR LE PLAN, à l'écart de tout tracé et de tout
    # panneau. Le clic Selenium sur le SVG se perd (doctrine du banc, redite en
    # tête de `conceptio_editor_test`) : on dispatche donc l'événement — mais on
    # ne triche pas sur la CIBLE. Elle est choisie par `elementFromPoint`, comme
    # un vrai clic, et le banc refuse de jouer si le point tombe sur un patch,
    # un élément de calque ou un panneau : la preuve serait fausse.
    def cliquer_le_plan_a_cote!
      resultat = page.evaluate_script(<<~JS)
        (() => {
          const svg = document.querySelector("[data-concept-canvas-target=svg]")
          const r = svg.getBoundingClientRect()
          const candidats = [ [ 0.06, 0.30 ], [ 0.06, 0.72 ], [ 0.45, 0.10 ], [ 0.85, 0.08 ] ]
          for (const [ fx, fy ] of candidats) {
            const x = r.left + r.width * fx, y = r.top + r.height * fy
            const cible = document.elementFromPoint(x, y)
            if (!cible) continue
            if (cible.closest("[data-patch-id], [data-feature-id], [data-canvas-panel], button, a, summary")) continue
            if (!svg.contains(cible)) continue
            const opts = { bubbles: true, cancelable: true, button: 0, clientX: x, clientY: y, pointerType: "mouse" }
            cible.dispatchEvent(new PointerEvent("pointerdown", opts))
            cible.dispatchEvent(new PointerEvent("pointerup", opts))
            return `ok ${fx},${fy} → <${cible.tagName.toLowerCase()}>`
          }
          return "aucun point libre du plan"
        })()
      JS
      assert_match(/\Aok /, resultat,
                   "le banc n'a pas trouvé de point du plan à cliquer : #{resultat}")
    end
end
