require "application_system_test_case"

# #1036 — LE TIROIR DE POINTAGE, MESURÉ. Trois retours d'usage de Michael du
# 2026-09-02, plus un défaut relevé par un agent frère (ISC-917).
#
# Ce banc ne juge rien à l'œil, parce que c'est précisément à l'œil que les trois
# défauts étaient passés : une date « qu'on ne voit pas bien », deux aplats « de
# la même couleur », un chevron de trop. Chacun se prouve par un nombre lu au
# navigateur — taille de rendu, `getComputedStyle`, compte d'éléments — et les
# valeurs d'AVANT sont écrites dans les messages d'assertion pour que la
# comparaison reste lisible le jour où quelqu'un rouvre ce fichier.
#
# Relevé sur le commit de base (tiroir ouvert, desktop 1440) :
#   date          286 × 28 px · 13 px · bordure rgba(0, 0, 0, 0) — invisible
#   segment actif rgb(91, 87, 129)   ← brand-600
#   bouton        rgb(91, 87, 129)   ← brand-600, LE MÊME au pixel près
#   chevrons      1 en balisage + 1 en image de fond = 2
class TimesheetTray1036SystemTest < ApplicationSystemTestCase
  MOBILE_390 = [ 390, 844 ].freeze

  # La cible au doigt, telle que WCAG 2.2 (2.5.8) la borne. C'est le seuil que
  # les 28 px d'avant ne passaient pas.
  CIBLE_AU_DOIGT = 44

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle",
                               creator: @user, time_tracking_enabled: true)
    @project.project_memberships.find_or_create_by!(user: @user)
  end

  # ── ISC-898 — la date se voit, et la mesure le dit ─────────────────────────

  test "le champ de date est un vrai champ : mesuré, bordé, atteignable au doigt" do
    ouvrir_le_tiroir_de_pointage!

    date = mesurer("[data-testid=tray-timesheet-date]")

    assert_operator date["h"], :>=, CIBLE_AU_DOIGT,
      "le champ de date rend #{date['h']} px de haut (28 px avant #1036) — sous la cible au doigt de #{CIBLE_AU_DOIGT} px"
    assert_equal "17px", date["fs"], "le corps du champ n'est pas celui du registre `.input` (13 px avant #1036)"
    assert_equal "rgb(255, 255, 255)", date["bg"],
      "le champ n'a pas le fond blanc des champs de l'app (transparent avant #1036)"
    # LA bordure franche : avant, `border: 1.5px solid transparent` — présente
    # dans la boîte, absente à l'œil. Un liseré transparent n'est pas un liseré.
    assert_not_equal "rgba(0, 0, 0, 0)", date["bc"],
      "la bordure du champ est encore transparente — c'est le défaut que Michael a signalé"
    assert_equal "rgb(133, 123, 110)", date["bc"], # --color-control (redesign 2026-10-24, 3,9:1)
      "la bordure n'est pas celle du registre des champs"

    # Et il reste ce qu'il était : prérempli à aujourd'hui, corrigeable sur place.
    assert_equal Date.current.to_s, find("[data-testid=tray-timesheet-date]").value
    js_fill "timesheet[worked_on]", (Date.current - 1).to_s
    assert_equal (Date.current - 1).to_s, find("[data-testid=tray-timesheet-date]").value

    capture("1036-tiroir-apres")
  end

  # ── ISC-899 — ce qui choisit et ce qui agit ne se peignent plus pareil ─────

  test "le segment retenu et le bouton d'enregistrement ne partagent plus leur aplat" do
    ouvrir_le_tiroir_de_pointage!

    # Le tiroir part sur « Semos » (2026-10-28) : on retient « Facturable »,
    # c'est lui que ce banc mesure à côté du bouton.
    js_click "label:has([data-testid=tray-timesheet-billable])"
    assert_selector "[data-testid=tray-timesheet-billable]:checked", visible: :all

    # Comparé par VALEUR, jamais par chaîne : Chrome rend tantôt `rgb(...)`,
    # tantôt `rgba(..., 1)` pour la même couleur.
    active  = teinte_posee!("[data-testid=tray-timesheet-billable]", [ 27, 23, 18, 1.0 ])
    button = lire_couleur(page.evaluate_script(
      "getComputedStyle(document.querySelector('[data-testid=tray-timesheet-submit]')).backgroundColor"
    ))

    # LE CRITÈRE, en une ligne : les deux étaient `rgb(91, 87, 129)` le 2026-09-02.
    assert_not_equal active, button,
      "le choix et l'action portent encore le même aplat (#{active.inspect}) — c'est le défaut d'ISC-899"

    # Un seul garde la couleur pleine de marque, et c'est celui qui AGIT.
    assert_equal [ 91, 87, 129, 1.0 ], button, "le bouton d'enregistrement a quitté `brand-600`"

    # L'état retenu reste ÉVIDENT — c'était la correction du 2026-08-21, et on ne
    # la défait pas en corrigeant celle-ci. Le renversement blanc-sur-encre pèse
    # 17,83:1 (`TraySegmentContrastTest` le calcule depuis les tokens).
    assert_equal "rgb(255, 255, 255)", couleur_de_texte("[data-testid=tray-timesheet-billable]"),
      "le segment retenu n'écrit plus en blanc sur son plein"
    assert_equal "600", page.evaluate_script(
      "getComputedStyle(document.querySelector('[data-testid=tray-timesheet-billable]').closest('label')).fontWeight"
    )

    # Le voisin n'est PAS peint : il laisse voir la gouttière `loam-100` de la
    # barre. C'est ce qui fait lire le contrôle comme un choix et non comme deux
    # boutons collés.
    assert_equal [ 0, 0, 0, 0.0 ], teinte_posee!("[data-testid=tray-timesheet-volunteer]", [ 0, 0, 0, 0.0 ]),
      "le segment au repos peint un fond au lieu de laisser voir la gouttière"
    assert_equal "rgb(237, 233, 227)", page.evaluate_script(
      "getComputedStyle(document.querySelector('[data-testid=tray-timesheet-billable]').closest('[role=radiogroup]')).backgroundColor"
    ), "la gouttière du sélecteur n'est plus `loam-100`"

    capture("1036-segment-facturable")
  end

  test "cliquer « Semos » bascule la pastille d'encre, et enregistre bien un Semos" do
    ouvrir_le_tiroir_de_pointage!
    # #1094 — `assert_selector`, qui ré-interroge, et non `find(…).checked?`, qui
    # lit le DOM une fois : le tiroir arrive par une Turbo Frame chargée à
    # l'ouverture, et sa première lecture peut tomber avant.
    assert_selector "[data-testid=tray-timesheet-volunteer]:checked", visible: :all
    js_click "label:has([data-testid=tray-timesheet-billable])"
    assert_selector "[data-testid=tray-timesheet-billable]:checked", visible: :all

    # `js_click` et non `choose(allow_label_click:)` : un clic synthétique
    # headless se perd par intermittence sur ce projet. Le geste testé reste le
    # même — cliquer le LIBELLÉ, puisque le radio est `sr-only`.
    js_click "label:has([data-testid=tray-timesheet-volunteer])"
    assert_selector "[data-testid=tray-timesheet-volunteer]:checked", visible: :all
    assert_no_selector "[data-testid=tray-timesheet-billable]:checked", visible: :all

    # La pastille a changé de camp, et elle est POSÉE (pas à mi-course de la
    # transition de 150 ms — un fond lu trop tôt rend une teinte intermédiaire).
    teinte_posee!("[data-testid=tray-timesheet-volunteer]", [ 27, 23, 18, 1.0 ])
    teinte_posee!("[data-testid=tray-timesheet-billable]", [ 0, 0, 0, 0.0 ])
    # La capture se prend ICI, la pastille encore à droite : après l'envoi, le
    # formulaire repart à zéro et l'image ne montrerait plus l'état
    # qu'elle prétend documenter.
    capture("1036-segment-semos")

    choisir_le_projet_du_tiroir! "Verger de Yvoir"
    js_fill "timesheet[hours]", "3"
    js_submit "[data-testid=tray-timesheet-submit]"
    assert_selector "[data-testid=tray-timesheet-saved]", wait: ATTENTE_SERVEUR

    row = Timesheet.where(user: @user).order(:created_at).last
    assert_not row.billable?, "le clic sur le libellé doit produire une ligne SEMOS (billable=false)"
    assert_equal 3.0, row.hours.to_f
  end

  # ── ISC-917 — un champ, un chevron ────────────────────────────────────────

  test "le sélecteur de projet ne porte plus qu'un chevron, celui du registre" do
    ouvrir_le_tiroir_de_pointage!

    # Le contrôleur `select-search` a pris la main : c'est le bouton qui est
    # visible, et le `<select>` natif qui se range. C'est l'état où les deux
    # chevrons se voyaient.
    assert_selector "[data-testid=tray-timesheet-project-button]"

    # « Aligné comme celui d'un `<select>` ordinaire du même écran » — et le
    # témoin ne peut pas être le `<select>` du tiroir : `select-search` lui pose
    # `sr-only` en se connectant, ce qui écrase ses paddings (mesuré : 0 px, et
    # ce banc l'a d'abord cru rouge à tort). On fabrique donc un `<select>`
    # ORDINAIRE dans la page — même feuille, même racine, mêmes tokens — et on
    # compare le bouton à lui. Le témoin vient du style vivant, pas d'un nombre
    # recopié qui divergerait le jour où la classe change de réserve.
    statement = page.evaluate_script(<<~JS)
      (() => {
        const b = document.querySelector('[data-testid=tray-timesheet-project-button]');
        const s = getComputedStyle(b);

        const temoin = document.createElement('select');
        temoin.className = 'select-sm';
        document.body.append(temoin);
        const t = getComputedStyle(temoin);
        const attendu = { pr: t.paddingRight, pos: t.backgroundPosition, taille: t.backgroundSize };
        temoin.remove();

        return { svg: b.querySelectorAll('svg').length, fond: s.backgroundImage !== 'none',
                 pr: s.paddingRight, pos: s.backgroundPosition, taille: s.backgroundSize,
                 attendu: attendu };
      })()
    JS

    assert_equal 0, statement["svg"],
      "le chevron du balisage est encore là — avec celui de `.select-sm` en fond, cela fait deux"
    assert statement["fond"], "le chevron de fond de `.select-sm` a disparu : c'est le mauvais des deux qui a cédé"

    expected = statement["attendu"]
    assert_equal expected["pr"], statement["pr"],
      "le bouton ne réserve pas au chevron la place qu'un `<select>` ordinaire lui réserve"
    assert_equal expected["pos"], statement["pos"],
      "le chevron du bouton n'est pas posé au même endroit que celui d'un `<select>` ordinaire"
    assert_equal expected["taille"], statement["taille"], "et pas à la même taille"
  end

  # ── Le mobile, et le geste complet ────────────────────────────────────────

  test "le tiroir tient à 390 px, et un pointage complet s'y enregistre" do
    ouvrir_le_tiroir_de_pointage!

    # La constante du banc reste l'autorité sur SA taille : le socle en propose
    # une par défaut, ce banc dit la sienne (#1225).
    en_mobile(largeur: MOBILE_390[0], hauteur: MOBILE_390[1]) do |width|
      assert_equal 390, width, "l'émulation CDP a bien pris (resize_to, lui, ment sous 500 px)"
      assert_selector "[data-testid=tray-timesheet-form]"

      # Le champ agrandi reste dans le tiroir : pas un pixel de débordement.
      overflowed = page.evaluate_script(
        "document.documentElement.scrollWidth > document.documentElement.clientWidth + 1"
      )
      assert_not overflowed, "le tiroir déborde horizontalement à 390 px"
      page.execute_script("window.scrollTo(200, 0)")
      assert_equal 0, page.evaluate_script("window.scrollX")

      # Et la date y garde sa cible au doigt — c'est là qu'elle sert le plus.
      assert_operator mesurer("[data-testid=tray-timesheet-date]")["h"], :>=, CIBLE_AU_DOIGT

      # #1139 — la rangée de PLUS. C'est elle qui rend ce test-ci intéressant
      # aujourd'hui : une cinquième rangée dans 390 px est exactement le genre
      # d'ajout qui fait déborder un tiroir sans qu'aucun test unitaire ne bouge.
      assert_selector "[data-testid=tray-timesheet-note]"
      assert_operator mesurer("[data-testid=tray-timesheet-note]")["w"], :<=, 390
    end

    choisir_le_projet_du_tiroir! "Verger de Yvoir"
    js_fill "timesheet[hours]", "2.5"
    js_fill "timesheet[description]", "Semisto Day"
    js_submit "[data-testid=tray-timesheet-submit]"
    assert_selector "[data-testid=tray-timesheet-saved]", wait: ATTENTE_SERVEUR

    row = Timesheet.where(user: @user).order(:created_at).last
    assert_equal 2.5, row.hours.to_f
    assert_not row.billable?, "le défaut du formulaire est « Semos » (2026-10-28)"
    assert_equal Date.current, row.worked_on
    # #1139 — la note voyage avec les heures, depuis le tiroir, sur un téléphone.
    assert_equal "Semisto Day", row.description
  end

  # ── #1139 — la note, telle qu'on la voit ──────────────────────────────────

  test "le tiroir porte la rangée Note, bornée, entre le projet et Facturable/Semos" do
    ouvrir_le_tiroir_de_pointage!

    field = find("[data-testid=tray-timesheet-note]")
    assert_equal Timesheet::NOTE_MAX.to_s, field["maxlength"]
    assert_equal I18n.t("ui.tray_timesheet_note_placeholder"), field["placeholder"]

    # SA PLACE, lue dans le document et non devinée du gabarit : après le
    # sélecteur de projet, avant le sélecteur Facturable/Semos. C'est l'ordre que
    # l'issue demande, et le seul qui laisse le geste finir sur son bouton.
    order = page.evaluate_script(<<~JS)
      (() => {
        const f = document.querySelector('[data-testid=tray-timesheet-form]');
        const n = f.querySelector('[data-testid=tray-timesheet-note]');
        const projet = f.querySelector('[data-testid=tray-timesheet-project-picker]');
        const nature = f.querySelector('[role=radiogroup]');
        const pos = (a, b) => a.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING;
        return { apres_projet: !!pos(projet, n), avant_nature: !!pos(n, nature) };
      })()
    JS
    assert order["apres_projet"], "la note doit venir APRÈS le projet"
    assert order["avant_nature"], "la note doit venir AVANT Facturable/Semos"

    # La borne du navigateur est la borne du serveur : une seule source.
    js_fill "timesheet[description]", "Semisto Day"
    assert_equal "Semisto Day", find("[data-testid=tray-timesheet-note]").value

    capture("1139-tiroir-note")
  end

  private

  # #1094 — RENOMMÉ : `ouvrir_le_tiroir!` est le nom d'une PARADE PARTAGÉE
  # (`ApplicationSystemTestCase`, #1074) qui déplie un `<details>` et exige son
  # attribut `open`. Ce helper-ci fait tout autre chose — il se connecte et ouvre
  # LE tiroir de pointage — et il masquait la parade dans tout ce fichier. Deux
  # sens sous un seul nom, c'est le genre de collision qui coûte une enquête.
  def ouvrir_le_tiroir_de_pointage!
    sign_in_as @user
    visit root_path(ancienne: 1)
    js_click "[data-testid=tray-toggle-timesheets]"
    assert_selector "[data-testid=tray-timesheet-form]", wait: ATTENTE_SERVEUR
  end

  # Taille de RENDU et style calculé d'un élément, en un aller-retour.
  def mesurer(selector)
    page.evaluate_script(<<~JS)
      (() => {
        const e = document.querySelector(#{selector.to_json});
        const r = e.getBoundingClientRect(), c = getComputedStyle(e);
        return { w: Math.round(r.width * 10) / 10, h: Math.round(r.height * 10) / 10,
                 fs: c.fontSize, bg: c.backgroundColor, bc: c.borderTopColor,
                 bw: c.borderTopWidth, radius: c.borderTopLeftRadius };
      })()
    JS
  end

  def couleur_de_texte(radio_selector)
    page.evaluate_script(
      "getComputedStyle(document.querySelector(#{radio_selector.to_json}).closest('label')).color"
    )
  end

  # Le `<label>` qui porte l'apparence du segment (le radio est `sr-only`).
  def segment(radio_selector)
    find(radio_selector, visible: :all).find(:xpath, "ancestor::label[1]")
  end

  # #1094 — LE HELPER MAISON EST PARTI, ET IL ÉTAIT FAUX.
  #
  # Il attendait DEUX LECTURES IDENTIQUES à 80 ms d'intervalle, budget 2 s en
  # dur, en tenant ça pour une preuve d'arrivée. L'état de DÉPART est stable lui
  # aussi : deux lectures prises avant le recalcul de style sont identiques, et
  # le helper rendait la teinte d'AVANT le clic. Mesuré le 2026-09-06 sur la
  # copie jumelle de `timesheet_tray_test` (charge 107) : « Expected [27, 23, 18],
  # Actual [0, 0, 0] », c'est-à-dire le fond transparent du segment non retenu.
  #
  # Deux copies du même helper d'attente dans deux fichiers, avec le même seuil
  # en dur — c'est déjà la leçon de #919 et de #1042. `couleur_posee!` vit
  # maintenant dans `ApplicationSystemTestCase`, attend l'ARRIVÉE de la couleur
  # ATTENDUE, et rougit en disant ce qu'il a lu.
  def teinte_posee!(radio_selector, expected)
    couleur_posee!(segment(radio_selector), attendue: expected)
  end

  # Les captures jointes à la PR : desktop, puis mobile 390 par émulation
  # d'appareil. Une capture prise dans une fenêtre qu'on croit à 390 px sans
  # qu'elle y soit est rassurante et fausse.
  #
  # #1358 — la pose mobile passe par `en_mobile` : vérification de la largeur
  # obtenue, attente de l'événement `resize` (#1347) avant la capture, et retour
  # au bureau en `ensure` même si la capture rougit.
  def capture(name)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)

    page.driver.browser.manage.window.resize_to(*ApplicationSystemTestCase::DESKTOP)
    page.execute_script("window.scrollTo(0, 0)")
    page.save_screenshot(dir.join("#{name}-desktop.png").to_s)

    en_mobile(largeur: MOBILE_390[0], hauteur: MOBILE_390[1]) do
      page.execute_script("window.scrollTo(0, 0)")
      page.save_screenshot(dir.join("#{name}-mobile390.png").to_s)
    end
  end
end
