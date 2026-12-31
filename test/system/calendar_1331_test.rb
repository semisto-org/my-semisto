require "application_system_test_case"

# #1331 (ISC-1406 / ISC-1408) — CE QUI NE SE PROUVE QU'UNE FOIS PEINT.
#
# Le reste de l'issue (attributs, infobulles, chevrons, ordre du DOM, requêtes)
# se lit dans le HTML servi : c'est `test/integration/calendar_1331_test.rb`.
# Ici on mesure deux choses qu'aucune assertion de DOM ne saurait dire :
#
#   · le titre occupe bien DEUX lignes, et pas une ni trois ;
#   · l'encre d'un événement « qui n'est pas le mien » est ATTÉNUÉE et pourtant
#     LISIBLE — contraste calculé depuis les couleurs rendues, pas depuis le nom
#     d'une classe Tailwind.
class Calendar1331SystemTest < ApplicationSystemTestCase
  # Le titre de la capture de Michael, celui qui se lisait « Visio avec Coralie
  # Chi… ». Court pour un humain, trop long pour une case de calendrier.
  # Redesign 2026-10-24 : le titre de la puce passe de 11 à 13 px (plancher) ;
  # « Visio avec Coralie Hadjadj » demande désormais trois lignes dans une case
  # de 77 px. Le banc garde son intention avec un titre qui en demande deux.
  TITRE_MOYEN = "Visio avec Coralie".freeze
  # 120 caractères : au-delà de deux lignes quelle que soit la case. C'est lui
  # qui doit s'arrêter net à la fin de la deuxième, ellipse comprise.
  TITRE_LONG = ("Atelier de conception participative du jardin-forêt de Beauvechain " \
                "avec les riverains et la commune").freeze

  setup do
    @stagiaire = users(:two)
    @patron    = users(:one)
    @hub       = hubs(:wallonie)
    @stagiaire.memberships.where.not(hub_id: @hub.id).delete_all
    @stagiaire.update!(full_name: "Lou Stagiaire")

    @collectif = projet("Cursus 2026-2027")
    @jour = Date.current.beginning_of_month + 14
    evenement(TITRE_MOYEN, @jour.to_time.change(hour: 9, min: 30), participants: [ @stagiaire ])
    evenement(TITRE_LONG,  @jour.to_time.change(hour: 11))
    evenement("Comite de pilotage", @jour.to_time.change(hour: 14))
  end

  def projet(name)
    p = Project.create!(hub: @hub, name: name, kind: "circle", access: "all_access", creator: @patron)
    p.install_tool!(kind: "schedule", name: "Calendrier", creator: @patron)
    p
  end

  def evenement(title, start, participants: [])
    rec = Recording.compose!(bucket: @collectif, creator: @patron,
                             parent: @collectif.tools.find_by(kind: "schedule").root_recording,
                             recordable: ScheduleEntry.new(starts_at: start, ends_at: start + 1.hour),
                             title: title)
    participants.each { |u| rec.recordable.participants << u }
    rec
  end

  # Lit, pour la puce dont l'infobulle contient `titre` : le nombre de lignes
  # PEINTES du titre, s'il a été coupé, et ce que le même texte mesurerait sur
  # UNE seule ligne. La dernière mesure est ce qui distingue « ça tient sur une
  # ligne, tant mieux » de « ça ne tenait pas, et la deuxième ligne l'a sauvé ».
  def lignes_du_titre(title)
    page.evaluate_script(<<~JS)
      (() => {
        const puce = [...document.querySelectorAll("[data-testid=cal-event]")]
          .find((n) => n.getAttribute("title")?.includes(#{title.to_json}))
        const t = puce.querySelector("[data-testid=cal-event-title]")
        const interligne = parseFloat(getComputedStyle(t).lineHeight)
        // Le même texte, à plat : combien mesurerait-il sans retour à la ligne ?
        const sonde = t.cloneNode(true)
        sonde.style.cssText = "position:absolute;visibility:hidden;white-space:nowrap;display:inline-block;width:auto"
        t.parentNode.appendChild(sonde)
        const surUneLigne = sonde.getBoundingClientRect().width
        sonde.remove()
        return {
          lignes: Math.round(t.clientHeight / interligne),
          interligne,
          coupe: t.scrollHeight > t.clientHeight + 1,
          largeurTitre: t.getBoundingClientRect().width,
          largeurPuce: puce.clientWidth,
          largeurUtile: puce.clientWidth - parseFloat(getComputedStyle(puce).paddingLeft) - parseFloat(getComputedStyle(puce).paddingRight),
          surUneLigne,
          basDuTitre: t.getBoundingClientRect().bottom,
          basDeLaPuce: puce.getBoundingClientRect().bottom
        }
      })()
    JS
  end

  # ── ISC-1406 — deux lignes au plus, deux lignes quand il le faut ────────────

  test "ISC-1406 un titre qui ne tenait pas sur une ligne se replie sur deux, en entier" do
    sign_in_as @stagiaire
    visit calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-event]", minimum: 3, wait: ATTENTE_SERVEUR

    m = lignes_du_titre(TITRE_MOYEN)
    assert_operator m["surUneLigne"], :>, m["largeurTitre"],
      "ce banc ne prouve rien si le titre tenait déjà sur une ligne (#{m.inspect})"
    assert_equal 2, m["lignes"], "le titre se replie sur DEUX lignes (#{m.inspect})"
    assert_not m["coupe"], "et à deux lignes il est lu EN ENTIER (#{m.inspect})"
  end

  test "ISC-1406 un titre à rallonge s'arrête à la fin de la deuxième ligne" do
    sign_in_as @stagiaire
    visit calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-event]", minimum: 3, wait: ATTENTE_SERVEUR

    m = lignes_du_titre(TITRE_LONG)
    assert_equal 2, m["lignes"], "deux lignes AU PLUS — pas trois, pas quatre (#{m.inspect})"
    assert m["coupe"], "au-delà, le titre est coupé : `line-clamp` pose l'ellipse (#{m.inspect})"
    assert_operator m["basDuTitre"], :<=, m["basDeLaPuce"] + 1,
      "le titre reste DANS sa puce (#{m.inspect})"
  end

  # #1379 — « 90 % de la puce » devient « toute la largeur UTILE » : avec la
  # colonne « À venir » (272 px) à côté de la grille, une case fait ~100 px et
  # son seul rembourrage pèse 13 % de la puce. L'invariant est inchangé : les
  # visages vivent sur leur propre ligne, rien d'autre que le rembourrage ne
  # réduit le titre.
  test "ISC-1406 le titre garde toute la largeur utile de la puce" do
    sign_in_as @stagiaire
    visit calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-event]", minimum: 3, wait: ATTENTE_SERVEUR

    m = lignes_du_titre(TITRE_LONG)
    assert_operator m["largeurTitre"], :>=, m["largeurUtile"] - 1,
      "les visages vivent sur la 2ᵉ ligne : ils ne volent pas un pixel au titre (#{m.inspect})"
  end

  test "ISC-1406/1412 rien ne déborde à 390 px, visages compris" do
    sign_in_as @stagiaire
    visit calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-event]", minimum: 3, wait: ATTENTE_SERVEUR

    # 900 px de haut, comme `calendar_887_test` : une grille de calendrier n'a de
    # sens que si le mois tient dans la vue.
    en_mobile(hauteur: 900) do |width|
      assert_equal 390, width, "l'émulation CDP a bien pris"
      # #1379 (ISC-1469) — sous 768 px la grille laisse la place au mini-mois
      # et à l'agenda : les trois événements s'y lisent en CARTES, visages
      # compris, et c'est ce rendu-là qui ne doit pas déborder.
      assert_no_selector "[data-testid=calendar-grid]"
      assert_selector "[data-testid=calendar-agenda-mobile] [data-testid=agenda-event]", minimum: 3, wait: ATTENTE_SERVEUR
      assert page.evaluate_script(
        "document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1"
      ), "la grille déborde à 390 px"
      assert_equal 0, page.evaluate_script("window.scrollX")
    end
  end

  # ── ISC-1408 — atténuée, mais lisible ───────────────────────────────────────
  #
  # Le contraste est CALCULÉ depuis les couleurs rendues (WCAG 2.1, formule de
  # luminance relative). Lire « la classe est `text-loam-600` » ne prouverait
  # rien : c'est la couleur peinte sur le fond peint qui se lit ou ne se lit pas.

  test "ISC-1408 l'encre d'un événement d'autrui reste au-dessus de 4,5:1" do
    sign_in_as @stagiaire
    visit calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-event]", minimum: 3, wait: ATTENTE_SERVEUR

    measures = page.evaluate_script(<<~JS)
      (() => {
        const canal = (c) => { c /= 255; return c <= 0.03928 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4) }
        const lum = (rgb) => {
          const [r, g, b] = rgb.match(/\\d+(\\.\\d+)?/g).slice(0, 3).map(Number)
          return 0.2126 * canal(r) + 0.7152 * canal(g) + 0.0722 * canal(b)
        }
        const contraste = (a, b) => {
          const [x, y] = [lum(a), lum(b)].sort((p, q) => q - p)
          return (x + 0.05) / (y + 0.05)
        }
        const puce = (sel) => document.querySelector(`[data-testid=cal-event][data-mine="${sel}"]`)
        // « Carnet de saison » (2026-11-27) : la puce d'autrui n'a plus de fond
        // à elle, elle se lit sur sa tuile. Le fond PEINT est le premier
        // fond opaque en remontant.
        const fondPeint = (n) => {
          for (let e = n; e; e = e.parentElement) {
            const c = getComputedStyle(e).backgroundColor
            const transparent = c === "transparent" || (c.startsWith("rgba") && c.replace(/ /g, "").endsWith(",0)"))
            if (c && !transparent) return c
          }
          return "rgb(255, 255, 255)"
        }
        const lire = (n) => {
          const titre = n.querySelector("[data-testid=cal-event-title]")
          return {
            encre: getComputedStyle(titre).color,
            fond: fondPeint(n),
            luminance: lum(getComputedStyle(titre).color)
          }
        }
        const autrui = lire(puce("false"))
        const mienne = lire(puce("true"))
        return {
          autrui, mienne,
          contrasteAutrui: contraste(autrui.encre, autrui.fond),
          contrasteMienne: contraste(mienne.encre, mienne.fond)
        }
      })()
    JS

    assert_operator measures["contrasteAutrui"], :>=, 4.5,
      "« pas la mienne » n'est pas « désactivée » : elle se lit (#{measures.inspect})"
    # Atténuée, tout de même : son encre est plus CLAIRE que celle d'un
    # événement qui me concerne — c'est ce qui fait le tri d'un coup d'œil.
    assert_operator measures["autrui"]["luminance"], :>, measures["mienne"]["luminance"],
      "l'encre d'autrui reste plus claire que la mienne (#{measures.inspect})"
    assert_not_equal measures["autrui"]["encre"], measures["mienne"]["encre"]
    assert_operator measures["contrasteMienne"], :>=, 4.5,
      "et la mienne aussi, évidemment (#{measures.inspect})"
  end

  # ── ISC-1407 / 1411 / 1412 — ce que l'écran montre, peint ───────────────────

  test "ISC-1407/1411/1412 la grille peinte : pas de pastille en case, flèches groupées, visages" do
    sign_in_as @stagiaire
    visit calendar_path(view: "calendar", month: Date.current.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-event]", minimum: 3, wait: ATTENTE_SERVEUR

    # ISC-1407 — la pastille a quitté la case ; le drapeau est dans l'attribut.
    assert_no_selector "[data-testid=cal-event] [data-testid=cal-event-mine]"
    assert_selector "[data-testid=cal-event][data-mine=true]", minimum: 1
    assert_selector "[data-testid=cal-event][data-mine=false]", minimum: 1

    # ISC-1412 — les visages sont là, et sur la LIGNE SECONDAIRE (sous le titre).
    assert_selector "[data-testid=cal-event-participants]", minimum: 1, wait: ATTENTE_SERVEUR
    assert page.evaluate_script(<<~JS), "les visages vivent sous le titre, pas à côté"
      (() => {
        const grappe = document.querySelector("[data-testid=cal-event-participants]")
        const puce = grappe.closest("[data-testid=cal-event]")
        const titre = puce.querySelector("[data-testid=cal-event-title]")
        return grappe.getBoundingClientRect().top >= titre.getBoundingClientRect().bottom - 1
      })()
    JS

    # ISC-1411 — les deux flèches côte à côte, à gauche, et rien entre elles.
    geometry = page.evaluate_script(<<~JS)
      (() => {
        const r = (s) => document.querySelector(s).getBoundingClientRect()
        return { prev: r("[data-testid=cal-prev]"), next: r("[data-testid=cal-next]"),
                 titre: r("[data-testid=cal-month-picker]") }
      })()
    JS
    assert_operator geometry["next"]["left"], :>=, geometry["prev"]["right"] - 1,
      "« suivant » est à droite de « précédent »"
    assert_operator geometry["next"]["right"], :<=, geometry["titre"]["left"] + 1,
      "les deux flèches sont AVANT le titre du mois — le curseur ne traverse plus la barre"
    assert_operator geometry["next"]["left"] - geometry["prev"]["right"], :<, 16,
      "elles se touchent presque : c'est tout l'objet du critère"
  end
end
