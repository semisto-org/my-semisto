require "application_system_test_case"

# #1257 (ISC-1280/1281/1284) — LA MY BAR DEPUIS UNE LENTILLE, DANS UN VRAI
# NAVIGATEUR.
#
# Le banc d'intégration dit que la barre est RENDUE sur les neuf lentilles. Il
# ne peut pas dire ce qui compte vraiment ici : est-ce que ça S'OUVRE. Chaque
# onglet est un `<details>` dont le contenu est une Turbo Frame paresseuse
# pointant vers une route — une barre recopiée sans ses ports d'attache
# s'afficherait parfaitement et ne ferait rien.
#
# Planto est la lentille témoin : sa lecture est ouverte à tout utilisateur
# connecté (`Interface::READ_OPEN_SHELLS`), donc aucun grant à poser et aucune
# fixture à inventer — le banc mesure la barre, pas un décor.
class MyBarOnLensTest < ApplicationSystemTestCase
  # Chaque panneau, et le repère de son contenu CHARGÉ (pas son enveloppe : le
  # `<turbo-frame>` d'accueil existe avant même que le panneau soit ouvert).
  PANNEAUX = {
    "events" => "[data-testid=tray-see-all]",
    "bookmarks" => "[data-testid=tray-see-all]",
    "my-activity" => "[data-testid=tray-see-all]",
    "timesheets" => "[data-testid=tray-timesheet-form]",
    "notes" => "[data-testid=notes-pad]"
  }.freeze

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    # Le panneau de pointage ne rend son FORMULAIRE que s'il existe au moins un
    # projet où pointer (sinon il dit, à raison, qu'il n'y en a pas). Ce banc
    # mesure le chargement du panneau depuis une lentille, pas l'état du décor :
    # on lui donne donc de quoi rendre sa forme pleine.
    @projet = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle",
                              creator: @user, time_tracking_enabled: true)
    @projet.project_memberships.find_or_create_by!(user: @user)
  end

  # ── ISC-1280 · les panneaux répondent DEPUIS une lentille ──────────────────

  PANNEAUX.each do |clef, repere|
    test "depuis Planto, le panneau « #{clef} » s'ouvre, charge son contenu et se referme" do
      sign_in_as @user
      visit planto_root_path
      assert_selector "footer.tn-my-bar"

      ouvrir_le_tiroir! "[data-testid=tray-#{clef}]"
      # Le contenu arrive par Turbo Frame : le `src` n'est posé qu'à l'ouverture.
      # S'il n'arrive pas, c'est que le panneau s'affiche sans rien faire — le
      # défaut exact qu'une recopie du seul `<footer>` aurait produit.
      assert_selector repere, wait: ATTENTE_SERVEUR
      assert_no_text "Chargement…"

      # 2026-10-28 — le pointage s'ouvre en modale centrée : son onglet est sous
      # le fond assombri, on le referme par son bouton « Fermer ».
      js_click(clef.to_s == "timesheets" ? "[data-testid=tray-close]" : "[data-testid=tray-toggle-#{clef}]")
      assert_no_selector "[data-testid=tray-#{clef}][open]", wait: ATTENTE_SERVEUR
    end
  end

  test "depuis Planto, « Mes tâches » ouvre sa popup — la coquille est bien hors du footer" do
    sign_in_as @user
    visit planto_root_path

    js_click "[data-testid=tray-toggle-tasks]"
    assert_selector "[data-testid=my-tasks-popup]", wait: ATTENTE_SERVEUR

    # LE PIÈGE, MESURÉ PLUTÔT QUE RELU : le `<footer>` porte un `backdrop-blur`,
    # il devient donc le bloc conteneur de tout descendant `fixed`. Une popup
    # rendue DANS la barre se replierait à sa taille — quelques dizaines de
    # pixels de haut, en bas de l'écran. On lit sa géométrie réelle.
    boite = page.evaluate_script(
      "document.querySelector('[data-testid=my-tasks-popup]').getBoundingClientRect().toJSON()"
    )
    hauteur_barre = page.evaluate_script(
      "document.querySelector('.tn-my-bar').getBoundingClientRect().height"
    )
    assert boite["height"] > hauteur_barre * 2,
      "la popup fait #{boite['height'].round} px de haut pour une barre de #{hauteur_barre.round} px — " \
      "elle s'est repliée DANS le footer, dont le `backdrop-blur` est son bloc conteneur"
  end

  # ── ISC-1280 · le voile du pad sous CE layout ─────────────────────────────
  #
  # Tailwind v4 : `@layer` bat la spécificité, et le voile est une règle d'état
  # posée hors layer. Rien ne garantit a priori qu'elle s'applique de la même
  # façon sous un autre shell — on le vérifie à l'écran, pas dans le fichier CSS.
  test "depuis Planto, ouvrir le pad de notes assombrit l'écran et la barre reste claire" do
    sign_in_as @user
    visit planto_root_path

    ouvrir_le_tiroir! "[data-testid=tray-notes]"
    assert_selector "[data-testid=notes-pad]", wait: ATTENTE_SERVEUR
    assert_eventually 1.0 do
      page.evaluate_script("parseFloat(getComputedStyle(document.querySelector('[data-testid=my-bar-veil]')).opacity)")
    end

    # ISC-943 sous ce layout : au centre d'une icône de la barre, le clic doit
    # atteindre l'icône — pas le voile.
    atteint = page.evaluate_script(<<~JS)
      (() => {
        const r = document.querySelector("[data-testid=tray-toggle-bookmarks]").getBoundingClientRect()
        const el = document.elementFromPoint(Math.round(r.left + r.width / 2), Math.round(r.top + r.height / 2))
        if (!el) return "rien"
        if (el.closest("[data-testid=my-bar-veil]")) return "voile"
        return el.closest("[data-testid=tray-toggle-bookmarks]") ? "icone" : el.tagName.toLowerCase()
      })()
    JS
    assert_equal "icone", atteint, "le voile passe DEVANT la barre : elle doit rester bien visible"

    js_click "[data-testid=tray-toggle-notes]"
    assert_eventually 0.0 do
      page.evaluate_script("parseFloat(getComputedStyle(document.querySelector('[data-testid=my-bar-veil]')).opacity)")
    end
  end

  # ── ISC-1281 · les raccourcis suivent ─────────────────────────────────────

  test "depuis Planto, ⇧E ouvre le panneau des événements" do
    sign_in_as @user
    visit planto_root_path
    assert_selector "[data-testid=tray-toggle-events]"

    page.driver.browser.action.key_down(:shift).send_keys("e").key_up(:shift).perform

    assert_selector "[data-testid=tray-events][open]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=tray-see-all]", wait: ATTENTE_SERVEUR
  end

  test "depuis Planto, « ? » ouvre l'aide clavier" do
    sign_in_as @user
    visit planto_root_path

    # Avant #1257, la cible `help` n'existait pas dans ce layout : le contrôleur
    # était branché et la touche ne trouvait rien à ouvrir.
    assert_selector "[data-testid=kbd-help]", visible: :all

    # LE BANC DIT CE QUE LA PAGE A REÇU. Une touche « perdue » et une touche
    # « reçue mais non câblée » donnent le même rouge ; sans ce mouchard, on
    # accuse le code d'un défaut de pilotage du navigateur (ou l'inverse).
    page.execute_script(
      "window.__touche = null; document.addEventListener('keydown', e => { window.__touche = e.key }, true)"
    )
    presser_point_interrogation!
    recue = page.evaluate_script("window.__touche")

    assert_selector "[data-testid=kbd-help]", visible: true, wait: ATTENTE_SERVEUR,
      text: I18n.t("ui.kbd_title")
  rescue Minitest::Assertion => erreur
    raise Minitest::Assertion, "#{erreur.message}\n(touche reçue par la page : #{recue.inspect})"
  end

  # ── ISC-1284 · mobile ─────────────────────────────────────────────────────
  #
  # 390 px par ÉMULATION D'APPAREIL (#1215) : `resize_to` ment sur ce projet —
  # Chrome headless refuse de descendre sa fenêtre sous ~500 px et prend la
  # mesure quand même.
  test "à 390 px, la barre tient sur trois lentilles et son panneau s'ouvre en entier" do
    sign_in_as @user
    poser_les_grants!

    [ planto_root_path, academio_root_path, administratio_deadlines_path(ancienne: 1) ].each do |chemin|
      visit chemin
      assert_selector "footer.tn-my-bar"

      en_mobile do |largeur|
        assert_equal 390, largeur

        debordement = page.evaluate_script(
          "document.documentElement.scrollWidth - document.documentElement.clientWidth"
        ).to_i
        assert debordement <= 0, "#{chemin} : débordement horizontal de #{debordement} px à 390 px"

        # La barre couvre la largeur, et le contenu ne se lit pas derrière elle :
        # le `<main>` réserve la place (`pb-24`).
        mesures = page.evaluate_script(<<~JS)
          (() => {
            const barre = document.querySelector(".tn-my-bar").getBoundingClientRect()
            const principal = document.querySelector("main")
            const style = getComputedStyle(principal)
            return { barre: barre.toJSON(), reserve: parseFloat(style.paddingBottom) }
          })()
        JS
        assert_in_delta 390, mesures["barre"]["width"], 1, "#{chemin} : la barre ne fait pas la largeur de l'écran"
        assert mesures["reserve"] >= mesures["barre"]["height"],
          "#{chemin} : réserve de #{mesures['reserve'].round} px sous une barre de " \
          "#{mesures['barre']['height'].round} px — le dernier élément se lirait derrière"
      end
    end
  end

  test "à 390 px depuis une lentille, le panneau s'ancre à la barre entière et reste à l'écran" do
    sign_in_as @user
    visit planto_root_path

    en_mobile do |largeur|
      ouvrir_le_tiroir! "[data-testid=tray-events]"
      assert_selector "[data-testid=tray-see-all]", wait: ATTENTE_SERVEUR

      boite = page.evaluate_script(
        "document.querySelector('[data-testid=tray-panel-events]').getBoundingClientRect().toJSON()"
      )
      assert boite["left"] >= -1, "le panneau déborde à gauche (#{boite['left'].round} px)"
      assert boite["right"] <= largeur + 1, "le panneau déborde à droite (#{boite['right'].round} px)"
      assert boite["top"] >= 0, "le panneau sort par le haut (#{boite['top'].round} px)"
    end
  end

  # ── Les captures jointes à la PR ──────────────────────────────────────────

  test "captures : la barre sur trois lentilles, desktop et mobile, panneau ouvert" do
    sign_in_as @user
    poser_les_grants!

    { "planto" => planto_root_path,
      "academio" => academio_root_path,
      "administratio" => administratio_deadlines_path(ancienne: 1) }.each do |nom, chemin|
      visit chemin
      assert_selector "footer.tn-my-bar"
      screenshot_responsive("1257-my-bar-#{nom}").each { |label, path| puts "SHOT #{nom} #{label}: #{path}" }
    end

    visit planto_root_path
    ouvrir_le_tiroir! "[data-testid=tray-events]"
    assert_selector "[data-testid=tray-see-all]", wait: ATTENTE_SERVEUR
    screenshot_responsive("1257-my-bar-panneau-ouvert").each { |label, path| puts "SHOT panneau #{label}: #{path}" }

    visit planto_root_path
    ouvrir_le_tiroir! "[data-testid=tray-notes]"
    assert_selector "[data-testid=notes-pad]", wait: ATTENTE_SERVEUR
    screenshot_responsive("1257-my-bar-pad-voile").each { |label, path| puts "SHOT pad #{label}: #{path}" }
  end

  private
    # ── « ? » NE SE TAPE PAS AVEC `send_keys` SUR CE BANC ─────────────────────
    #
    # Mesuré ici le 2026-09-17, mouchard `keydown` en place :
    #   action.send_keys("?")                       → la page reçoit `key: "M"`
    #   action.key_down(:shift).send_keys("/")      → l'aide ne s'ouvre pas
    # chromedriver traduit le CARACTÈRE en une touche physique qu'il déduit d'un
    # code, et le résultat n'est pas la touche demandée. Un vrai clavier, lui,
    # envoie bien `key: "?"` sur ⇧+/ — c'est ce que le contrôleur écoute, et il a
    # raison de l'écouter.
    #
    # `Input.dispatchKeyEvent` de CDP pose l'événement tel qu'un clavier le
    # produit — même chemin d'entrée que le navigateur, `code` physique, modifieur
    # ⇧ (bit 8) et texte compris. Ce n'est PAS un `dispatchEvent` JS : rien n'est
    # synthétisé côté page, et le test continue donc de prouver le câblage réel.
    def presser_point_interrogation!
      touche = { key: "?", code: "Slash", windowsVirtualKeyCode: 191,
                 nativeVirtualKeyCode: 191, modifiers: 8 }
      # `text` sur l'appui seulement : CDP refuse net un paramètre nul (mesuré —
      # « invalid argument: Invalid parameters »), et un relâchement ne porte
      # aucun texte de toute façon.
      page.driver.browser.execute_cdp("Input.dispatchKeyEvent", **touche, type: "keyDown", text: "?")
      page.driver.browser.execute_cdp("Input.dispatchKeyEvent", **touche, type: "keyUp")
    end

    # Academio et Administratio sont hub-scopées : sans grant, la lentille
    # renvoie à l'accueil et la capture montrerait Projecto.
    def poser_les_grants!
      %w[academio administratio].each do |clef|
        InterfaceGrant.find_or_create_by!(user: @user, interface: clef, hub: @hub)
      end
    end
end
