require "application_system_test_case"

# #1379 (ISC-1465/1466/1467/1468/1469) — CE QUI NE SE PROUVE QU'UNE FOIS PEINT.
#
# Le HTML servi (couleurs, filtres, contenu des bulles, groupes « À venir »,
# repli de l'agenda) est prouvé par `test/integration/calendar_1379_test.rb`.
# Ici on mesure ce qu'aucune assertion de DOM ne saurait dire :
#
#   · la bulle s'ouvre SANS changer d'URL, reste DANS le viewport pour une puce
#     du lundi comme du dimanche, se ferme à Échap et au clic extérieur, et le
#     focus revient à ce qu'on avait cliqué (ISC-1465) ;
#   · les 7 colonnes ont la même largeur, week-end compris (ISC-1467) ;
#   · la carte d'agenda a un `border-radius` CALCULÉ de 0 px (ISC-1468) ;
#   · « À venir » passe SOUS la grille, pleine largeur (ISC-1466, 2026-11-27) ;
#   · à 390 px : mini-mois, agenda, bulle en panneau du bas, toucher un jour
#     fait défiler, et la page ne défile pas horizontalement (ISC-1469).
class Calendar1379SystemTest < ApplicationSystemTestCase
  setup do
    @lecteur = users(:two)
    @patron  = users(:one)
    @hub     = hubs(:wallonie)
    @lecteur.memberships.where.not(hub_id: @hub.id).delete_all
    @lecteur.update!(full_name: "Lou Stagiaire")

    # #1382 — les VRAIS pôles, types croisés : le pôle se lit sur `Pole`.
    @hub.ensure_default_poles!
    @pole_academy = @hub.poles.find_by!(canonical_key: "academy")
    @pole_design  = @hub.poles.find_by!(canonical_key: "design_lab")
    @formation = projet("Cursus 2026-2027", "circle", pole: @pole_academy)
    @design    = projet("Design Labs", "academy", pole: @pole_design)

    # Une semaine pleine AU MILIEU du mois courant : son lundi et son dimanche
    # sont les deux bords de la grille, là où une bulle mal placée déborde.
    @lundi    = (Date.current.beginning_of_month + 7).beginning_of_week(:monday)
    @dimanche = @lundi + 6
    @evt_lundi    = evenement(@formation, "Weekly Academy du lundi", @lundi.in_time_zone.change(hour: 9),
                              participants: [ @lecteur ], organisateurs: [ @patron ])
    @evt_dimanche = evenement(@design, "Chantier du dimanche", @dimanche.in_time_zone.change(hour: 14))
  end

  def projet(nom, kind, pole: nil)
    p = Project.create!(hub: @hub, name: nom, kind: kind, access: "all_access", creator: @patron, pole: pole)
    p.install_tool!(kind: "schedule", name: "Calendrier", creator: @patron)
    p
  end

  def evenement(projet, titre, debut, participants: [], organisateurs: [])
    rec = Recording.compose!(bucket: projet, creator: @patron,
                             parent: projet.tools.find_by(kind: "schedule").root_recording,
                             recordable: ScheduleEntry.new(starts_at: debut, ends_at: debut + 1.hour),
                             title: titre)
    participants.each  { |u| rec.recordable.participants << u }
    organisateurs.each { |u| rec.recordable.organizers << u }
    rec
  end

  def ouvrir_le_calendrier(view: "calendar")
    sign_in_as @lecteur
    visit calendar_path(view: view, month: Date.current.strftime("%Y-%m"), ancienne: 1)
    wait_for_stimulus("calendar-bubble")
  end

  def puce(titre) = "[data-testid=calendar-grid] [data-testid=cal-event][title*='#{titre}']"

  # La boîte PEINTE de la bulle, et la fenêtre.
  def boite_de_la_bulle
    page.evaluate_script(<<~JS)
      (() => {
        const b = document.querySelector("[data-testid=cal-bubble]")
        const r = b.getBoundingClientRect()
        return { hidden: b.hidden, left: r.left, right: r.right, top: r.top, bottom: r.bottom,
                 width: r.width, vw: document.documentElement.clientWidth, vh: window.innerHeight,
                 sheet: b.hasAttribute("data-sheet") }
      })()
    JS
  end

  def assert_dans_le_viewport(b, contexte)
    assert_operator b["left"], :>=, 0, "#{contexte} — la bulle sort à gauche (#{b.inspect})"
    assert_operator b["right"], :<=, b["vw"] + 0.5, "#{contexte} — la bulle sort à droite (#{b.inspect})"
    assert_operator b["top"], :>=, 0, "#{contexte} — la bulle sort en haut (#{b.inspect})"
    assert_operator b["bottom"], :<=, b["vh"] + 0.5, "#{contexte} — la bulle sort en bas (#{b.inspect})"
  end

  # ── ISC-1465 — la bulle ─────────────────────────────────────────────────────

  test "ISC-1465 la bulle s'ouvre sans changer d'URL, dans le viewport, pour le lundi comme pour le dimanche" do
    ouvrir_le_calendrier
    avant = current_url

    [ [ "Weekly Academy du lundi", "lundi" ], [ "Chantier du dimanche", "dimanche" ] ].each do |titre, jour|
      js_click(puce(titre))
      assert_selector "[data-testid=cal-bubble]:not([hidden]) [data-testid=bubble-title]", text: titre, wait: ATTENTE_SERVEUR
      assert_equal avant, current_url, "ouvrir la bulle ne navigue pas"
      b = boite_de_la_bulle
      assert_dans_le_viewport(b, jour)
      assert_not b["sheet"], "à 1440 px, c'est une bulle, pas un panneau du bas"
      # À côté de la puce, pas par-dessus.
      p = page.evaluate_script("document.querySelector(#{puce(titre).to_json}).getBoundingClientRect().toJSON()")
      assert(b["left"] >= p["right"] - 1 || b["right"] <= p["left"] + 1 || b["top"] >= p["bottom"] - 1,
             "#{jour} — la bulle se pose à droite, à gauche ou dessous (#{b.inspect} / #{p.inspect})")
    end
  end

  test "ISC-1465 Échap et clic extérieur ferment, le focus revient à la puce" do
    ouvrir_le_calendrier

    js_click(puce("Weekly Academy du lundi"))
    assert_selector "[data-testid=cal-bubble]:not([hidden])", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=cal-bubble] [data-testid=bubble-role]", text: "Tu y participes"
    assert_equal "bubble-open", page.evaluate_script("document.activeElement?.dataset?.testid"),
      "à l'ouverture, le focus va dans la bulle"

    # `frapper_touche!` et non `page.send_keys` : sous trois workers, une touche
    # synthétique se perd (#1073) — le socle mesure sa RÉCEPTION et ne rejoue
    # que si elle n'est jamais arrivée.
    frapper_touche!("[data-testid=cal-bubble] [data-testid=bubble-open]", :escape) do
      page.has_selector?("[data-testid=cal-bubble][hidden]", visible: :all)
    end
    assert_equal "cal-event", page.evaluate_script("document.activeElement?.dataset?.testid"),
      "à la fermeture, le focus revient à la puce"
    assert_includes page.evaluate_script("document.activeElement.getAttribute('title')"), "Weekly Academy du lundi"

    js_click(puce("Chantier du dimanche"))
    assert_selector "[data-testid=cal-bubble]:not([hidden])", wait: ATTENTE_SERVEUR
    page.execute_script("document.querySelector('[data-testid=calendar-title]').click()")
    assert_selector "[data-testid=cal-bubble][hidden]", visible: :all, wait: ATTENTE_SERVEUR

    js_click(puce("Chantier du dimanche"))
    find("[data-testid=cal-bubble] [data-testid=bubble-close]").click
    assert_selector "[data-testid=cal-bubble][hidden]", visible: :all, wait: ATTENTE_SERVEUR
  end

  test "ISC-1465 « Ouvrir » mène à la page de l'événement" do
    ouvrir_le_calendrier
    js_click(puce("Weekly Academy du lundi"))
    assert_selector "[data-testid=cal-bubble]:not([hidden])", wait: ATTENTE_SERVEUR
    js_click("[data-testid=cal-bubble] [data-testid=bubble-open]")
    assert_current_path schedule_entry_path(@evt_lundi), wait: ATTENTE_SERVEUR
  end

  # ── ISC-1477 (#1382) — cliquer une pastille de pôle ─────────────────────────

  test "ISC-1477 cliquer la pastille d'un pôle éteint ses événements et la passe en pointillé ; la recliquer rallume tout" do
    ouvrir_le_calendrier
    pastille = "[data-testid=calendar-pole-pill][data-pole='#{@pole_design.id}']"
    assert_selector "#{pastille}[data-on=true]", text: "Design Lab"
    assert_selector puce("Chantier du dimanche")
    assert_equal "solid", page.evaluate_script("getComputedStyle(document.querySelector(#{pastille.to_json})).borderTopStyle")

    js_click(pastille)
    assert_selector "#{pastille}[data-on=false]", wait: ATTENTE_SERVEUR
    assert_no_selector puce("Chantier du dimanche")
    # Le pôle Academy reste allumé.
    assert_selector puce("Weekly Academy du lundi")
    assert_equal "dashed", page.evaluate_script("getComputedStyle(document.querySelector(#{pastille.to_json})).borderTopStyle"),
      "une pastille éteinte est en pointillé"
    assert_includes CGI.unescape(current_url), "poles[]="

    js_click(pastille)
    assert_selector "#{pastille}[data-on=true]", wait: ATTENTE_SERVEUR
    assert_selector puce("Chantier du dimanche")
    assert_not_includes CGI.unescape(current_url), "poles[]=", "tout rallumé = plus de paramètre"
  end

  # ── ISC-1467 — 7 colonnes égales ────────────────────────────────────────────

  test "ISC-1467 les 7 colonnes ont la même largeur à ±1 px, week-end compris" do
    ouvrir_le_calendrier
    largeurs = page.evaluate_script(<<~JS)
      [...document.querySelectorAll("[data-testid=calendar-grid] [data-testid^=day-cell-]")]
        .slice(7, 14).map((c) => c.getBoundingClientRect().width)
    JS
    assert_equal 7, largeurs.size
    assert_operator largeurs.max - largeurs.min, :<=, 1, "colonnes inégales : #{largeurs.inspect}"
  end

  # ── ISC-1466 — « À venir » ──────────────────────────────────────────────────
  #
  # 2026-11-27 (« Carnet de saison », maquette C) : la colonne de 272 px à
  # droite réduisait les cases à ~95 px. La grille reprend toute la largeur et
  # « À venir » passe dessous.

  test "ISC-1466 à 1440 px, « À venir » est SOUS la grille, qui prend toute la largeur" do
    ouvrir_le_calendrier
    m = page.evaluate_script(<<~JS)
      (() => {
        const g = document.querySelector("[data-testid=calendar-grid]").getBoundingClientRect()
        const u = document.querySelector("[data-testid=calendar-upcoming]").getBoundingClientRect()
        return { grilleBas: g.bottom, venirHaut: u.top, grilleLargeur: g.width, venirLargeur: u.width }
      })()
    JS
    assert_operator m["venirHaut"], :>=, m["grilleBas"], m.inspect
    assert_in_delta m["grilleLargeur"], m["venirLargeur"], 1, m.inspect
  end

  # ── ISC-1468 — cartes sans border-radius ────────────────────────────────────

  test "ISC-1468 la carte d'agenda a un border-radius calculé de 0 px et un liseré de 3 px" do
    ouvrir_le_calendrier(view: "agenda")
    assert_selector "[data-testid=calendar-agenda] [data-testid=agenda-event]", minimum: 2, wait: ATTENTE_SERVEUR
    s = page.evaluate_script(<<~JS)
      (() => {
        const c = getComputedStyle(document.querySelector("[data-testid=calendar-agenda] [data-testid=agenda-event]"))
        return { radius: c.borderTopLeftRadius + " " + c.borderBottomRightRadius, gauche: c.borderLeftWidth }
      })()
    JS
    assert_equal "0px 0px", s["radius"]
    assert_equal "3px", s["gauche"]
  end

  # ── ISC-1469 / ISC-1465 — le téléphone ──────────────────────────────────────

  test "ISC-1469 à 390 px : mini-mois, agenda, défilement au jour, aucun débordement, bulle en panneau du bas" do
    ouvrir_le_calendrier
    en_mobile(hauteur: 844) do |largeur|
      assert_equal 390, largeur
      assert_selector "[data-testid=calendar-minimonth]", wait: ATTENTE_SERVEUR
      assert_no_selector "[data-testid=calendar-grid]"
      assert_no_selector "[data-testid=calendar-view-toggle]"
      assert_selector "[data-testid=calendar-agenda-mobile] [data-testid=agenda-event]", minimum: 2
      assert_equal page.evaluate_script("window.innerWidth"), page.evaluate_script("document.documentElement.scrollWidth"),
        "scrollWidth == innerWidth : la page ne défile pas horizontalement"

      # Toucher le dimanche fait défiler l'agenda jusqu'à lui.
      #
      # #1382 — le toucher du jour passe par Turbo, qui TERMINE sa navigation
      # (rendu de la page, puis `turbo:load`) un peu APRÈS le défilement. Un clic
      # sur la ligne d'agenda glissé entre les deux ouvrait la bulle… dans une
      # page aussitôt remplacée : panneau neuf, caché, et le banc rougissait
      # plus loin (mesuré : `turbo:render` puis `turbo:load` après le toucher,
      # sur `main` comme sur cette branche — 1 passage sur 5 ici). On attend la
      # fin de la navigation avant de toucher la ligne.
      page.execute_script("window.scrollTo(0, 0)")
      page.execute_script(<<~JS)
        window.__jourCharge = false
        document.addEventListener("turbo:load", () => { window.__jourCharge = true }, { once: true })
      JS
      js_click("[data-testid=minimonth-day-#{@dimanche.iso8601}]")
      assert_eventually(true) { page.evaluate_script("window.__jourCharge") }
      assert_eventually(true) do
        page.evaluate_script(<<~JS)
          (() => { const r = document.getElementById("agenda-#{@dimanche.iso8601}").getBoundingClientRect()
                   return r.top >= 0 && r.top < window.innerHeight })()
        JS
      end

      js_click("[data-testid=calendar-agenda-mobile] [data-testid=agenda-event][title='Chantier du dimanche']")
      assert_selector "[data-testid=cal-bubble]:not([hidden])", wait: ATTENTE_SERVEUR
      b = boite_de_la_bulle
      assert b["sheet"], "sous 768 px, la bulle devient un panneau du bas (#{b.inspect})"
      assert_in_delta 0, b["left"], 1
      assert_in_delta b["vw"], b["width"], 1, "pleine largeur"
      assert_in_delta b["vh"], b["bottom"], 1, "collée en bas"
      radius = page.evaluate_script("getComputedStyle(document.querySelector('[data-testid=cal-bubble]')).borderTopLeftRadius")
      assert_equal "16px", radius, "coins hauts arrondis"
    end
  end
end
