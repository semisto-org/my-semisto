require "application_system_test_case"

# ISC-1215 — LA CAPTURE MOBILE NE MENT PLUS, ET NE PEUT PLUS MENTIR EN SILENCE.
#
# `screenshot_responsive` / `screenshot_fullpage` produisaient leur vue mobile
# en redimensionnant la FENÊTRE. Chrome headless refuse de descendre une fenêtre
# sous ~500 px de large : il remonte à 500, prend la capture, et ne lève rien.
# Le PNG partait dans la PR en prétendant montrer 414 px. Quatre agents (#1206,
# #1179, #1171, #1192) ont contourné le helper chacun de leur côté ; #1215 remet
# la parade DANS le helper, avec un garde-fou qui rougit.
#
# Ce banc porte les quatre preuves :
#   1. la mesure du défaut — le plancher de la fenêtre existe, l'émulation le franchit ;
#   2. la capture mobile fait vraiment 390 px CSS (780 px de PNG à dSF 2) ;
#   3. un viewport qui ne correspond pas à la demande fait ÉCHOUER le helper,
#      au lieu de lui faire écrire un PNG faux ;
#   4. après capture, la fenêtre est rendue à son état desktop.
class ScreenshotViewportTest < ApplicationSystemTestCase
  setup do
    sign_in_as users(:one)
    visit root_path(ancienne: 1)
    assert_selector "body", wait: ATTENTE_SERVEUR
  end

  # En-tête PNG : signature 8 octets, longueur 4, "IHDR", puis largeur et
  # hauteur sur 4 octets big-endian. Aucune dépendance, aucune image chargée en
  # mémoire — on lit 24 octets.
  def dimensions_png(chemin)
    entete = File.binread(chemin, 24)
    [ entete[16, 4].unpack1("N"), entete[20, 4].unpack1("N") ]
  end

  # Le viewport de MISE EN PAGE — la largeur sur laquelle le CSS a été résolu.
  # `window.innerWidth` rend le viewport VISUEL, qui suit le dézoom : les deux
  # divergent dès qu'une page déborde, et c'est la mise en page qui compte ici.
  def largeur_effective
    page.evaluate_script("document.documentElement.clientWidth").to_i
  end

  def echelle_de_page
    page.evaluate_script("window.visualViewport ? window.visualViewport.scale : 1")
  end

  # ── 1. LA MESURE DU DÉFAUT ──────────────────────────────────────────────────
  #
  # Ce test ne garde pas une règle du produit : il garde la RAISON du correctif.
  # Le jour où Chrome laissera enfin passer une fenêtre de 390 px, il rougira —
  # et ce sera la bonne nouvelle qui autorise à simplifier le helper.
  test "la fenêtre Chrome a un plancher de largeur, l'émulation d'appareil ne l'a pas" do
    demandee = MOBILE.first

    page.driver.browser.manage.window.resize_to(*MOBILE)
    par_la_fenetre = largeur_effective

    page.driver.browser.manage.window.resize_to(*DESKTOP)
    emuler_viewport!(*MOBILE, dpr: MOBILE_DPR, mobile: true)
    par_lemulation = largeur_effective
    rendre_la_fenetre_au_desktop!

    puts "[1215] largeur demandée #{demandee} · par resize_to #{par_la_fenetre} · " \
         "par émulation CDP #{par_lemulation}"

    assert_operator par_la_fenetre, :>, demandee,
      "si Chrome obéit désormais à resize_to sous 500 px, #{demandee} px auraient été rendus " \
      "— relire #1215 avant de conclure, le helper peut peut-être se simplifier"
    assert_equal demandee, par_lemulation,
      "l'émulation d'appareil doit rendre EXACTEMENT la largeur demandée"
  end

  # ── 1 bis. LE DÉZOOM, L'AUTRE MENSONGE, DERRIÈRE LE PREMIER ─────────────────
  #
  # L'émulation d'appareil seule ne suffisait pas. Dès qu'une page est plus large
  # que l'appareil, Chrome DÉZOOME pour tout faire tenir : la mise en page reste
  # à 390 px, mais le rendu — donc la capture — part à l'échelle 0,58, soit
  # 667 px de large. Trente-cinq bancs du dépôt étaient dans ce cas au banc
  # complet du 2026-09-13, avec des échelles de 0,95 à 0,40. Un vrai téléphone
  # obéit à `initial-scale=1` et laisse déborder ; on pose donc l'échelle à 1.
  test "une page qui déborde ne fait ni dézoomer ni élargir la capture" do
    page.execute_script(<<~JS)
      const large = document.createElement("div")
      large.id = "large-1215"
      large.style.width = "900px"
      large.style.height = "40px"
      large.style.background = "repeating-linear-gradient(90deg,#ccc 0 20px,#eee 20px 40px)"
      document.body.appendChild(large)
    JS

    emuler_viewport!(*MOBILE, dpr: MOBILE_DPR, mobile: true)
    echelle = echelle_de_page.to_f
    mise_en_page = largeur_effective
    visuel = page.evaluate_script(
      "Math.round(window.visualViewport ? window.visualViewport.width : window.innerWidth)"
    ).to_i
    deborde = page.evaluate_script("document.documentElement.scrollWidth").to_i
    rendre_la_fenetre_au_desktop!

    puts "[1215] contenu de 900 px sur un appareil de #{MOBILE.first} px — échelle #{echelle} · " \
         "mise en page #{mise_en_page} px · viewport visuel #{visuel} px · scrollWidth #{deborde} px"

    assert_equal 1.0, echelle,
      "Chrome a dézoomé : la capture ne serait plus à l'échelle d'un téléphone"
    assert_equal MOBILE.first, mise_en_page
    assert_equal MOBILE.first, visuel
    assert_operator deborde, :>, MOBILE.first,
      "le décor de ce test doit vraiment déborder, sinon il ne prouve rien"

    chemins = screenshot_responsive("1215-garde-debordement")
    assert_equal [ MOBILE.first * MOBILE_DPR, MOBILE.last * MOBILE_DPR ],
                 dimensions_png(chemins[:mobile]),
                 "une page qui déborde ne doit pas élargir le PNG"
  end

  # ── 1 ter. LE FRAGMENT SERVI SANS GABARIT ───────────────────────────────────
  #
  # `layout: false` ⇒ pas de `<meta name="viewport">` ⇒ Chrome retombe sur sa
  # largeur héritée de 980 px, et la capture « 390 » montre 980 px de mise en
  # page. Relevé sur `search_parity_test` au banc complet du 2026-09-13.
  test "un document sans meta viewport est quand même mis en page à la largeur de l'appareil" do
    page.execute_script("document.querySelectorAll('meta[name=viewport]').forEach(m => m.remove())")
    assert_equal 0, page.evaluate_script("document.querySelectorAll('meta[name=viewport]').length")

    emuler_viewport!(*MOBILE, dpr: MOBILE_DPR, mobile: true)
    mise_en_page = largeur_effective
    rendre_la_fenetre_au_desktop!

    assert_equal MOBILE.first, mise_en_page,
      "sans `<meta viewport>`, Chrome met en page sur sa largeur héritée de 980 px"
  end

  # ── 2. LA CAPTURE EST CE QU'ELLE PRÉTEND ÊTRE ───────────────────────────────
  #
  # C'est le test qui était ROUGE avant #1215 : la vue mobile sortait en 500 px
  # de large. Le PNG mobile fait MOBILE_DPR fois la largeur CSS — 780 px de
  # fichier pour un rendu de 390 px, et c'est 390 qui juge une mise en page.
  test "screenshot_responsive rend un desktop 1440 et un mobile 390, mesurés dans le PNG" do
    chemins = screenshot_responsive("1215-garde-responsive")

    assert_equal [ DESKTOP.first * DESKTOP_DPR, DESKTOP.last * DESKTOP_DPR ],
                 dimensions_png(chemins[:desktop]),
                 "la capture desktop doit faire #{DESKTOP.first} px CSS à dSF #{DESKTOP_DPR}"
    assert_equal [ MOBILE.first * MOBILE_DPR, MOBILE.last * MOBILE_DPR ],
                 dimensions_png(chemins[:mobile]),
                 "la capture mobile doit faire #{MOBILE.first} px CSS à dSF #{MOBILE_DPR}"
  end

  # La pleine page doit dépasser le viewport SANS élargir la mise en page : on
  # allonge donc la page pour de bon (3000 px de plus), et l'on exige à la fois
  # une image plus haute que le cadre visible et une largeur restée à la largeur
  # de l'appareil. C'est la double contrainte que la première version du
  # correctif violait — elle étirait le viewport et Chrome rendait 667 px.
  test "screenshot_fullpage dépasse le viewport sans élargir la mise en page" do
    page.execute_script(<<~JS)
      const cale = document.createElement("div")
      cale.id = "cale-1215"
      cale.style.height = "3000px"
      document.body.appendChild(cale)
    JS

    chemins = screenshot_fullpage("1215-garde-fullpage")

    largeur_desktop, hauteur_desktop = dimensions_png(chemins[:desktop])
    largeur_mobile, hauteur_mobile = dimensions_png(chemins[:mobile])

    assert_equal DESKTOP.first * DESKTOP_DPR, largeur_desktop
    assert_equal MOBILE.first * MOBILE_DPR, largeur_mobile
    assert_operator hauteur_desktop, :>, DESKTOP.last * DESKTOP_DPR
    assert_operator hauteur_mobile, :>, MOBILE.last * MOBILE_DPR
  end

  # ── 3. LE GARDE-FOU MORD ────────────────────────────────────────────────────
  #
  # On remet le helper dans l'ancien monde — la pose du viewport redevient un
  # `resize_to` — et l'on exige qu'il ROUGISSE au lieu d'écrire un PNG. Aucun
  # des 292 + 170 appelants n'a à y penser : le garde vit dans le helper.
  #
  # Minitest 6 ne livre plus `minitest/mock` : le remplacement de méthode est
  # posé à la main sur le singleton de l'instance, restauré en `ensure`.
  test "une largeur effective qui ne suit pas la demande fait échouer le helper, sans PNG" do
    mobile_attendu = Rails.root.join("tmp", "screenshots", "1215-garde-menteuse-mobile.png")
    FileUtils.rm_f(mobile_attendu)

    define_singleton_method(:poser_viewport!) do |largeur, hauteur, **_reste|
      page.driver.browser.manage.window.resize_to(largeur, hauteur)
    end

    erreur = assert_raises(Minitest::Assertion) do
      screenshot_responsive("1215-garde-menteuse")
    end
    assert_match(/viewport de mise en page/, erreur.message)
    assert_match(/#{MOBILE.first}/, erreur.message)
    refute File.exist?(mobile_attendu),
      "le helper a écrit un PNG mobile alors que le viewport ne suivait pas la demande"
  ensure
    singleton_class.send(:remove_method, :poser_viewport!) if singleton_class.method_defined?(:poser_viewport!)
    rendre_la_fenetre_au_desktop!
  end

  # ── 4. AUCUN TEST SUIVANT N'HÉRITE D'UN VIEWPORT ÉMULÉ ──────────────────────
  test "après capture, la fenêtre est revenue au desktop" do
    screenshot_responsive("1215-garde-restitution")

    assert_equal DESKTOP.first, largeur_effective
    assert_equal DESKTOP_DPR, page.evaluate_script("window.devicePixelRatio").to_i
  end

  test "après une capture pleine page, la fenêtre est revenue au desktop" do
    screenshot_fullpage("1215-garde-restitution-fullpage")

    assert_equal DESKTOP.first, largeur_effective
    assert_equal DESKTOP_DPR, page.evaluate_script("window.devicePixelRatio").to_i
    # La hauteur rendue est celle de la FENÊTRE (900 px moins l'habillage du
    # navigateur), pas celle du viewport émulé, qui valait la page entière.
    assert_operator page.evaluate_script("window.innerHeight").to_i, :<, DESKTOP.last
  end

  # ── 5. #1225 — `en_mobile` EST CELUI DU SOCLE, ET IL HÉRITE DES TROIS PARADES ─
  #
  # Vingt-six bancs posaient leur propre `en_mobile` : émulation CDP brute, puis
  # `yield window.innerWidth`. Cet oracle-là est le viewport VISUEL — celui qui
  # s'élargit quand la page déborde. Mesuré le 2026-09-14 sur `password_screens`,
  # au moment où le banc grossit sa carte à 600 px : mise en page 390 px,
  # `window.innerWidth` 616 px. Les quatre tests qui suivent gardent le helper
  # hissé : il rend la largeur de MISE EN PAGE, y compris quand le débordement
  # naît AU MILIEU du bloc ; il honore la taille demandée ; il rend la fenêtre au
  # desktop même quand le bloc rougit ; et il refuse d'exécuter le bloc dans un
  # viewport qui ne suit pas la demande.

  test "en_mobile tient la mise en page à 390 px, même quand le débordement naît dans le bloc" do
    vue = avant = apres = echelle = deborde = nil

    en_mobile do |largeur|
      vue = largeur
      avant = page.evaluate_script("window.innerWidth").to_i

      # Le débordement apparaît ICI, après la pose du viewport : c'est le cas
      # réel — un menu qu'on ouvre, une carte qui grossit — et c'est celui que
      # les copies locales ne voyaient pas.
      page.execute_script(<<~JS)
        const large = document.createElement("div")
        large.id = "large-1225"
        large.style.width = "1200px"
        large.style.height = "40px"
        document.body.appendChild(large)
      JS

      apres = largeur_effective
      echelle = echelle_de_page.to_f
      deborde = page.evaluate_script("document.documentElement.scrollWidth").to_i
    end

    puts "[1225] débordement né dans le bloc — largeur rendue au bloc #{vue} px · " \
         "innerWidth avant #{avant} px · mise en page après #{apres} px · " \
         "échelle #{echelle} · scrollWidth #{deborde} px"

    assert_equal MOBILE.first, vue,
      "le bloc doit recevoir la largeur CSS réellement obtenue, pas celle qu'on espérait"
    assert_equal MOBILE.first, apres,
      "la mise en page doit rester celle d'un téléphone quand le contenu déborde"
    assert_equal 1.0, echelle,
      "Chrome a dézoomé : tout ce que le banc mesure ensuite serait à une autre échelle"
    assert_operator deborde, :>, MOBILE.first,
      "le décor de ce test doit vraiment déborder, sinon il ne prouve rien"
  end

  # Les tailles propres des bancs sont PRÉSERVÉES, pas écrasées : `calendar_887`
  # et `everything_891` demandent 900 px de haut, `timesheet_tray_1036` passe sa
  # constante. Une taille demandée doit être une taille obtenue.
  test "en_mobile honore la taille demandée, et cette taille est vraiment obtenue" do
    largeur_vue = hauteur_vue = nil

    en_mobile(largeur: 320, hauteur: 900) do |largeur|
      largeur_vue = largeur
      hauteur_vue = page.evaluate_script("window.visualViewport.height").to_i
    end

    assert_equal 320, largeur_vue, "une largeur autre que MOBILE doit être obtenue telle quelle"
    assert_equal 900, hauteur_vue, "et la hauteur demandée aussi"
  end

  test "en_mobile rend la fenêtre au desktop, même quand le bloc rougit" do
    assert_raises(Minitest::Assertion) do
      en_mobile { flunk "échec volontaire au milieu du bloc" }
    end

    assert_equal DESKTOP.first, largeur_effective,
      "un bloc rouge laisserait sinon le viewport émulé au test SUIVANT"
    assert_equal DESKTOP_DPR, page.evaluate_script("window.devicePixelRatio").to_i
  end

  # Le garde-fou de #1215 vit dans `emuler_viewport!` ; `en_mobile` en hérite
  # sans que l'auteur d'un banc ait eu à y penser. On remet la POSE dans l'ancien
  # monde et l'on exige que le bloc ne s'exécute pas du tout.
  test "en_mobile échoue bruyamment, et n'exécute pas son bloc, si la largeur ne suit pas" do
    define_singleton_method(:poser_viewport!) do |largeur, hauteur, **_reste|
      page.driver.browser.manage.window.resize_to(largeur, hauteur)
    end

    bloc_execute = false
    erreur = assert_raises(Minitest::Assertion) do
      en_mobile { bloc_execute = true }
    end

    assert_match(/viewport de mise en page/, erreur.message)
    assert_not bloc_execute,
      "le bloc a tourné dans un viewport qui ne suivait pas la demande — il aurait menti"
  ensure
    singleton_class.send(:remove_method, :poser_viewport!) if singleton_class.method_defined?(:poser_viewport!)
    rendre_la_fenetre_au_desktop!
  end

  # ── 6. #1347 — LA POSE EST ATTENDUE, PAS SEULEMENT DEMANDÉE ─────────────────
  #
  # `setDeviceMetricsOverride` met `clientWidth` à jour tout de suite et POSTE
  # le redimensionnement du widget. Entre les deux, `scrollWidth` et
  # `innerWidth` disent encore l'ANCIENNE largeur : `my_bar_overflow_1269_test`
  # a accusé une PR innocente de « 277 px de débordement » sur une page qui ne
  # débordait pas, une fois sur trois selon l'ordre de ses tests. La barrière
  # est l'événement `resize` — la seule chose que le renderer dispatche APRÈS
  # avoir appliqué la taille, et la seule qui ne confonde pas un widget périmé
  # avec un vrai débordement (`innerWidth` vaut 900 dans les deux cas).
  test "emuler_viewport! attend le resize du renderer avant de rendre la main" do
    rendre_la_fenetre_au_desktop!
    avant = page.evaluate_script("window.innerWidth").to_i
    assert_operator avant, :>, MOBILE.first, "le décor part bien d'une largeur de bureau"

    emuler_viewport!(*MOBILE, dpr: MOBILE_DPR, mobile: true)
    attendu = pose_du_viewport
    mesures = page.evaluate_script(
      "[window.innerWidth, document.documentElement.scrollWidth]").map(&:to_i)
    rendre_la_fenetre_au_desktop!

    assert_equal true, attendu,
      "le helper a rendu la main sans avoir ATTENDU le `resize` du renderer — " \
      "la barrière de #1347 a sauté (#{attendu.inspect})"
    assert_equal MOBILE.first, mesures.first,
      "`innerWidth` est resté sur l'ancien widget (#{mesures.first} px)"
    assert_operator mesures.last, :<=, MOBILE.first + 1,
      "`scrollWidth` suivait encore l'ancien widget (#{mesures.last} px) — " \
      "tout banc qui mesure ici accuserait la page d'un débordement qui n'existe pas"
  end

  # LA GARDE INVERSE : la barrière ne doit pas attendre un `resize` qui ne
  # viendra jamais. Quand la taille demandée est déjà celle du widget — deux
  # `en_mobile` de suite, la vue mobile de `screenshot_responsive` reprise — le
  # jalon le dit et le helper rend la main tout de suite. Sans ça, chaque
  # seconde pose coûterait `ATTENTE_VIEWPORT` secondes, à des centaines
  # d'appelants.
  test "emuler_viewport! ne s'attarde pas quand la taille est déjà posée" do
    emuler_viewport!(*MOBILE, dpr: MOBILE_DPR, mobile: true)

    depart = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    emuler_viewport!(*MOBILE, dpr: MOBILE_DPR, mobile: true)
    ecoule = Process.clock_gettime(Process::CLOCK_MONOTONIC) - depart

    assert_equal :deja_pose, pose_du_viewport,
      "la seconde pose devait reconnaître une taille déjà posée, elle a attendu un `resize`"
    assert_operator ecoule, :<, ATTENTE_VIEWPORT,
      "la seconde pose a attendu un `resize` qui ne pouvait pas venir (#{ecoule.round(2)} s)"
  ensure
    rendre_la_fenetre_au_desktop!
  end
end
