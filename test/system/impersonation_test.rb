require "application_system_test_case"

# ISC-239/240 — captures de l'impersonation superadmin : surface (recherche +
# journal) et bandeau permanent pendant une session active.
#
# ISC-1232 (#1241) — la surface a changé de nature : plus de liste plate des
# admins, une RECHERCHE. Le banc part donc d'un écran vide (aucun candidat tant
# qu'on n'a rien tapé), saisit un motif, et capture le résultat — c'est l'écran
# que Michael utilisera, pas une liste qui n'existe plus.
class ImpersonationSystemTest < ApplicationSystemTestCase
  setup do
    @super = users(:one).tap { |u| u.update!(superadmin: true) }
    @target = User.create!(email_address: "camille.delvaux@example.com", password: "s3cret-pass",
                           full_name: "Camille Delvaux")
    Membership.create!(user: @target, hub: hubs(:wallonie), role: "member")
    @autre = User.create!(email_address: "noe.delvaux@example.com", password: "s3cret-pass",
                          full_name: "Noé Delvaux")
    Membership.create!(user: @autre, hub: hubs(:catalunya), role: "admin")
  end

  test "la surface d'impersonation cherche, et ne liste rien avant qu'on cherche; screenshots" do
    sign_in_as @super
    # v2 : l'adresse v1 mène à l'écran React (`/app/network/impersonations`).
    visit network_impersonations_path
    assert_selector "[data-testid=prises-identite-recherche]"

    # L'écran nu ne propose PERSONNE : c'est le sens d'ISC-1232.
    assert_field "Nom, prénom ou e-mail"
    assert_no_selector "[data-testid=prise-identite-candidat]"

    chercher!("delv")

    # Une ligne par (personne, hub), rôle affiché, bouton « Entrer ».
    assert_selector "[data-testid=prise-identite-candidat]", count: 2
    assert_selector "[data-testid=prise-identite-role][data-role=member]"
    assert_selector "[data-testid=prise-identite-role][data-role=admin]"
    assert_selector "[data-testid=prise-identite-entrer]", count: 2
    assert_text "Camille Delvaux"

    # À 390 px, rien ne déborde — MESURÉ, pas regardé. La première capture
    # mobile de cette PR montrait `camille.delvaux@example.com`, mot insécable,
    # passant sous la pastille de rôle ; la rangée se plie depuis.
    en_mobile do |viewport|
      assert_equal 390, viewport, "le viewport doit vraiment faire 390 px, sinon la mesure ment"
      debord = page.evaluate_script(<<~JS)
        (() => {
          const li = document.querySelector('[data-testid=prise-identite-candidat]')
          return { ligne: li.scrollWidth - li.clientWidth,
                   document: document.documentElement.scrollWidth - document.documentElement.clientWidth }
        })()
      JS
      assert_operator debord["ligne"], :<=, 0, "la rangée de résultat déborde à 390 px"
      assert_operator debord["document"], :<=, 0, "la page déborde latéralement à 390 px"
    end

    screenshot_fullpage("network-impersonation-recherche")
  end

  # v2 : le bandeau vit AUSSI dans l'app React. Sans lui, un superadmin entré
  # dans la peau de quelqu'un ne voyait plus, sur /app, au nom de qui il agissait.
  test "dans l'app, le bandeau dit pour qui l'on agit, se replie, et « Quitter » rend la session" do
    sign_in_as @super
    chercher!("camille.delvaux")
    js_click "[data-testid=prise-identite-entrer]"
    assert_selector "[data-testid=prise-identite-bandeau]" # l'accueil de l'app, rechargé
    assert_current_path "/app"

    visit "/app/outils/sondages"
    within "[data-testid=prise-identite-bandeau]" do
      assert_text "Tu agis en tant que #{@target.display_name}"
    end
    # Au téléphone, le bandeau reste dans le flux : collant, il prendrait une
    # grande part de l'écran et cacherait l'élément qui reçoit le focus.
    en_mobile do
      assert_equal "static", page.evaluate_script(
        "getComputedStyle(document.querySelector('[data-testid=prise-identite-bandeau]')).position"
      )
    end
    within("[data-testid=prise-identite-bandeau]") { js_click :button, "Réduire" }
    assert_selector "[data-testid=prise-identite-languette]"
    assert_no_selector "[data-testid=prise-identite-bandeau]"
    # Repliée, la languette garde sa place dans le flux : elle ne recouvre
    # jamais le titre de la page, ni au bureau ni au téléphone.
    assert_languette_au_dessus_du_titre "1280 px"
    en_mobile { assert_languette_au_dessus_du_titre "390 px" }
    en_mobile(largeur: 320) { assert_languette_au_dessus_du_titre "320 px" }
    # La v1 lit le même état de session : la languette, pas le bandeau complet.
    visit root_path(ancienne: 1)
    assert_selector "[data-testid=impersonation-tab]"

    visit "/app/outils/sondages"
    js_click "[data-testid=prise-identite-languette]"
    within("[data-testid=prise-identite-bandeau]") { js_click :button, "Quitter" }
    assert_current_path "/app/network/impersonations"
    assert_selector "[data-testid=prises-identite-recherche]"
    assert_no_selector "[data-testid=prise-identite-bandeau]"
    attendre_en_base!("session encore ouverte") { ImpersonationSession.open.none? }
  end

  def assert_languette_au_dessus_du_titre(contexte)
    assert_selector "h1"
    ecart = page.evaluate_script(<<~JS)
      (() => {
        const l = document.querySelector('[data-testid=prise-identite-languette]').getBoundingClientRect()
        const h = document.querySelector('main h1').getBoundingClientRect()
        return h.top - l.bottom
      })()
    JS
    assert_operator ecart, :>=, 0, "la languette recouvre le titre (#{contexte})"
  end

  # ── ISC-1363/1364 (#1321) — L'ÉDITEUR SOUS PRISE D'IDENTITÉ ─────────────────
  #
  # Michael, en visio avec Gaëtan le 2026-09-19, connecté « en tant que Gaëtan » :
  # « les outils du bas de l'éditeur n'apparaissent pas » — il a dû quitter la
  # prise d'identité pour continuer sa démo. Deux défauts cumulés, et ce banc les
  # mesure tous les deux dans un VRAI navigateur, parce qu'aucun test serveur ne
  # peut dire où un pixel atterrit :
  #
  #   1. le bandeau prenait ~40 px DANS LE FLUX d'un `body` en `h-dvh
  #      overflow-hidden` dont l'éditeur réclamait déjà 100dvh — les 40 derniers
  #      pixels tombaient sous la ligne de flottaison, sans barre de défilement.
  #   2. le bandeau ne se repliait pas.
  #
  # L'ORACLE EST LE HIT-TESTING, pas la présence du nœud : un élément « présent »
  # mais hors cadre satisfait `assert_selector` et reste inatteignable au doigt.
  # `elementFromPoint` est ce que fait un clic — c'est la méthode déjà retenue
  # par `conceptio_editor_test` pour le verrou de calque (ISC-495).
  class SousPriseDidentite < ApplicationSystemTestCase
    setup do
      @super = users(:one).tap { |u| u.update!(superadmin: true) }
      @hub = hubs(:wallonie)
      @gaetan = User.create!(email_address: "gaetan.impersonne@example.com", password: "s3cret-pass",
                             full_name: "Gaëtan Delvaux")
      Membership.create!(user: @gaetan, hub: @hub, role: "member")

      @design = Project.create!(hub: @hub, name: "Jardin-forêt de la visio", kind: "design",
                                creator: @super, access: "all_access")
      scene = Recording.compose!(bucket: @design, creator: @super,
                                 recordable: Concept.new(width_m: 30, height_m: 20), title: "Concept")
      Tool.create!(project: @design, kind: "plan", root_recording: scene, position: 99)
    end

    test "sous prise d'identité, le bas de l'éditeur reste atteignable et le bandeau se replie" do
      prendre_lidentite_de_gaetan!
      visit project_conception_editor_path(@design)

      assert_selector "[data-testid=impersonation-banner]"
      assert_selector "[data-testid=canvas-zoom]"

      # ── ISC-1363, déplié : le dernier pixel de la bande basse est DANS le
      # cadre, et un clic l'atteint. Avant le correctif, il vivait ~24 px sous la
      # ligne de flottaison d'un conteneur qui ne défile pas.
      assert_bas_de_leditateur_atteignable "bandeau déplié"
      capture_de_leditateur "impersonation-editeur-bandeau-deploye"

      # ── ISC-1364 : « Réduire » → la languette, et rien d'autre.
      js_click "[data-testid=impersonation-collapse]"
      assert_selector "[data-testid=impersonation-tab]"
      assert_no_selector "[data-testid=impersonation-banner]"
      assert_text "Gaëtan"
      # La sortie N'EST PAS sur la languette : un clic pour rouvrir, un clic pour
      # quitter — jamais de sortie par accident.
      assert_no_selector "[data-testid=impersonation-quit]"
      # Repliée, elle ne prend aucune hauteur : le bas reste atteignable.
      assert_bas_de_leditateur_atteignable "bandeau replié"
      assert_languette_hors_du_chrome "1440 px, replié"
      capture_de_leditateur "impersonation-editeur-bandeau-replie"

      # ── Un clic sur la languette rouvre le bandeau complet.
      js_click "[data-testid=impersonation-tab]"
      assert_selector "[data-testid=impersonation-banner]"
      assert_selector "[data-testid=impersonation-quit]"
      assert_no_selector "[data-testid=impersonation-tab]"
    end

    # ── ISC-1365 — LE MODE LECTEUR SUIT. Son bandeau (« Mode lecteur —
    # consultation seule ») est un second `flex-none` dans la colonne, sous le
    # bandeau de prise d'identité : deux bandes en haut, et le bas doit rester
    # atteignable — déplié comme replié.
    test "lecteur ET prise d'identité en même temps : le bas de l'éditeur reste atteignable" do
      prendre_lidentite_de_gaetan!
      visit project_conception_editor_path(@design)
      assert_selector "[data-testid=impersonation-banner]"

      find("[data-testid=role-switch] summary").click
      find("[data-testid=role-reader]").click
      assert_selector "[data-testid=reader-banner]", text: "Mode lecteur : consultation seule."
      assert_selector "[data-testid=impersonation-banner]"
      assert_bas_de_leditateur_atteignable "lecteur + bandeau déplié"

      js_click "[data-testid=impersonation-collapse]"
      assert_selector "[data-testid=impersonation-tab]"
      assert_selector "[data-testid=reader-banner]"
      assert_bas_de_leditateur_atteignable "lecteur + bandeau replié"
      capture_de_leditateur "impersonation-editeur-lecteur-replie"
    end

    test "l'état replié survit à la navigation, et la languette ne fait pas déborder le mobile" do
      prendre_lidentite_de_gaetan!
      visit root_path(ancienne: 1)
      js_click "[data-testid=impersonation-collapse]"
      assert_selector "[data-testid=impersonation-tab]"

      # Une page SUIVANTE, servie par Turbo Drive : elle arrive déjà repliée —
      # aucun flash du bandeau complet, parce que l'état est en session.
      visit project_conception_editor_path(@design)
      assert_selector "[data-testid=impersonation-tab]"
      assert_no_selector "[data-testid=impersonation-banner]"
      assert_bas_de_leditateur_atteignable "après navigation, replié"

      en_mobile do |viewport|
        assert_equal 390, viewport, "le viewport doit vraiment faire 390 px, sinon la mesure ment"
        assert_selector "[data-testid=impersonation-tab]"
        debord = page.evaluate_script(
          "document.documentElement.scrollWidth - document.documentElement.clientWidth"
        )
        assert_operator debord, :<=, 0, "la languette fait déborder la page à 390 px"
        assert_bas_de_leditateur_atteignable "390 px, replié"
        assert_languette_hors_du_chrome "390 px, replié"
        capture_de_leditateur "impersonation-editeur-390-replie"

        # Rouvert au téléphone : le bandeau complet prend sa hauteur naturelle
        # (il peut passer sur deux lignes) et le bas reste atteignable — c'est
        # précisément ce que garantit la colonne flex d'ISC-1363.
        js_click "[data-testid=impersonation-tab]"
        assert_selector "[data-testid=impersonation-banner]"
        assert_bas_de_leditateur_atteignable "390 px, déplié"
        capture_de_leditateur "impersonation-editeur-390-deploye"
      end
    end

    private

    # Le vrai chemin, pas un raccourci de session : on cherche la personne dans
    # la surface superadmin et on clique « Entrer ». C'est ce que Michael a fait.
    def prendre_lidentite_de_gaetan!
      sign_in_as @super
      visit "/app/network/impersonations?q=gaetan.impersonne"
      assert_selector "[data-testid=prise-identite-entrer]", count: 1
      js_click "[data-testid=prise-identite-entrer]"
      # Le serveur a basculé la session ; l'écran recharge l'accueil de l'app, bandeau compris.
      assert_selector "[data-testid=prise-identite-bandeau]"
    end

    # Deux mesures, pas une : la géométrie (le nœud est-il DANS le cadre ?) et le
    # hit-testing (un clic l'atteint-il ?). La première nomme le défaut d'ISC-1363
    # en clair ; la seconde est celle qui compte pour un doigt.
    def assert_bas_de_leditateur_atteignable(contexte)
      mesure = page.evaluate_script(<<~JS)
        (() => {
          const z = document.querySelector('[data-testid=canvas-zoom]')
          if (!z) return { erreur: 'pas de bande basse' }
          const r = z.getBoundingClientRect()
          const y = r.bottom - 3
          const el = document.elementFromPoint(r.x + r.width / 2, y)
          return { bas: Math.round(r.bottom),
                   fenetre: Math.round(window.innerHeight),
                   atteint: !!(el && el.closest('[data-testid=canvas-zoom]')) }
        })()
      JS
      assert_nil mesure["erreur"], "#{contexte} : #{mesure['erreur']}"
      assert_operator mesure["bas"], :<=, mesure["fenetre"],
        "#{contexte} : le bas de la bande basse est à #{mesure['bas']} px pour une fenêtre de " \
        "#{mesure['fenetre']} px — il est coupé, exactement le défaut d'ISC-1363"
      assert mesure["atteint"],
        "#{contexte} : aucun clic n'atteint le bas de la bande basse de l'éditeur"
    end

    # Capture cadrée sur la FENÊTRE, et sur sa hauteur RÉELLE : ce qui est en
    # cause ici, c'est précisément ce que la fenêtre montre — et ce qu'elle
    # coupait. Cadrer sur les 900 px demandés à `resize_to` plutôt que sur
    # `innerHeight` (~755 px, le chrome de Chrome en moins) ajouterait sous
    # l'image une bande grise hors viewport, qu'un relecteur lirait comme une
    # page qui s'arrête trop tôt — l'inverse de ce que la capture prouve.
    # La languette est `fixed` en haut de page : elle passe AU-DESSUS du chrome de
    # l'éditeur. Ancrée à droite (PR #1328), elle recouvrait « Enregistré » — le
    # seul élément du chrome collé au bord haut-droit. Centrée, elle tombe sur
    # l'espace vide entre le titre et les boutons. On le MESURE : aucun des
    # éléments utiles du chrome ne croise son rectangle, et un clic au centre de
    # chacun l'atteint encore.
    def assert_languette_hors_du_chrome(contexte)
      mesure = page.evaluate_script(<<~JS)
        (() => {
          const tab = document.querySelector('[data-testid=impersonation-tab]')
          if (!tab) return { erreur: 'pas de languette' }
          const t = tab.getBoundingClientRect()
          const croise = (r) => !(r.right <= t.left || r.left >= t.right || r.bottom <= t.top || r.top >= t.bottom)
          const chevauches = []
          for (const id of ['save-state', 'editor-project', 'editor-back', 'role-switch', 'versions-button', 'save-version-button']) {
            const el = document.querySelector(`[data-testid=${id}]`)
            if (!el) continue
            const r = el.getBoundingClientRect()
            if (r.width === 0) continue
            const sous = document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2)
            if (croise(r) || !(sous && sous.closest(`[data-testid=${id}]`))) chevauches.push(id)
          }
          return { chevauches, languette: [Math.round(t.left), Math.round(t.right)] }
        })()
      JS
      assert_nil mesure["erreur"], "#{contexte} : #{mesure['erreur']}"
      assert_empty mesure["chevauches"],
        "#{contexte} : la languette (x #{mesure['languette'].join('→')}) recouvre #{mesure['chevauches'].join(', ')}"
    end

    def capture_de_leditateur(nom)
      dir = Rails.root.join("tmp", "screenshots")
      FileUtils.mkdir_p(dir)
      largeur = page.evaluate_script("document.documentElement.clientWidth").to_i
      hauteur = page.evaluate_script("window.innerHeight").to_i
      capturer_cadre!(dir.join("#{nom}.png").to_s,
                      { "x" => 0, "y" => 0, "width" => largeur, "height" => hauteur })
    end
  end

  private

  # #1241 — LA FRAPPE NE SE POSE PAS, ET CE BANC L'A MESURÉ.
  #
  # Première écriture : `fill_in "q"` puis `.click`. L'écran revenait avec le
  # champ VIDE et aucun résultat — le formulaire était bien parti, avec `q=""`.
  # Le second oracle (relire `.value` dans le DOM avant de soumettre) a nommé le
  # coupable sans ambiguïté : `Expected: "delv" / Actual: ""` — la frappe
  # synthétique s'est perdue, exactement la flakiness que le dépôt mesure depuis
  # #696, et la recherche n'y était pour rien. On passe donc par les helpers
  # déterministes du dépôt, écrits pour ça : `js_fill` (qui VÉRIFIE la valeur
  # posée) puis `js_submit` (requestSubmit sur le form du bouton).
  # v2 : la recherche vit dans l'adresse de l'écran React (`?q=`), le même
  # chemin que le formulaire ; la saisie au clavier se perd sur ce banc.
  def chercher!(motif)
    visit "/app/network/impersonations?#{{ q: motif }.to_query}"
    assert_selector "[data-testid=prises-identite-recherche]"
  end
end
