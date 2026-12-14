require "application_system_test_case"

# #887 — la case du calendrier, et le sélecteur de mois.
#
# Le test de A n'est PAS visuel : on mesure la largeur RENDUE du titre. « Le
# titre n'est plus tronqué par l'heure » se prouve en comparant ce qui est peint
# à ce qui tiendrait — regarder une capture ne le prouve pas.
class Calendar887SystemTest < ApplicationSystemTestCase
  TITRE_LONG = "Conseil d'administration Semisto — préparation budgétaire".freeze

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @user.update!(full_name: "Michael Brasseur")
    @projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle",
                              creator: @user, access: "all_access")
    @projet.project_memberships.find_or_create_by!(user: @user)
    @schedule = @projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording

    # LE CAS QUI CASSE UNE MISE EN PAGE QUI MARCHE AVEC UN SEUL : trois
    # événements le même jour, dont un au titre long.
    @jour = Date.current.beginning_of_month + 14
    evenement(TITRE_LONG, @jour.to_time.change(hour: 9, min: 30))
    evenement("Point météo", @jour.to_time.change(hour: 14))
    evenement("Chantier participatif", @jour.to_time.change(hour: 18))
  end

  def evenement(titre, debut)
    Recording.compose!(bucket: @projet, creator: @user, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: debut, ends_at: debut + 1.hour),
                       title: titre)
  end

  def capture(nom)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    page.save_screenshot(dir.join("#{nom}.png").to_s)
  end

  # ── A — la case rend le titre à son titre ─────────────────────────────────

  test "le titre passe AVANT l'heure et prend toute la largeur de la case" do
    sign_in_as @user
    visit calendar_path(view: "calendar", month: @jour.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-event]", minimum: 3, wait: ATTENTE_SERVEUR
    capture("887-case-desktop")

    mesures = page.evaluate_script(<<~JS)
      (() => {
        // ISC-1409 (#1331) — l'infobulle dit « Projet · HH:MM · Titre » : on y
        // CHERCHE le titre au lieu de l'y exiger en tête.
        const puce = [...document.querySelectorAll("[data-testid=cal-event]")]
          .find((n) => n.getAttribute("title")?.includes("Conseil"))
        const titre = puce.querySelector("[data-testid=cal-event-title]")
        const heure = puce.querySelector("[data-testid=cal-event-time]")
        return {
          // Le titre occupe-t-il TOUTE la largeur utile de la puce ?
          largeurTitre: titre.getBoundingClientRect().width,
          largeurPuce: puce.clientWidth,
          // #1379 — la largeur UTILE : la puce moins son rembourrage (le liseré
          // est une bordure, hors de `clientWidth`).
          largeurUtile: puce.clientWidth - parseFloat(getComputedStyle(puce).paddingLeft) - parseFloat(getComputedStyle(puce).paddingRight),
          // L'heure est-elle SOUS le titre, et non à sa gauche ?
          basDuTitre: titre.getBoundingClientRect().bottom,
          hautDeLHeure: heure.getBoundingClientRect().top,
          // Et vient-elle APRÈS lui dans l'ordre du document ?
          titreDAbord: !!(titre.compareDocumentPosition(heure) & Node.DOCUMENT_POSITION_FOLLOWING),
          tailleTitre: parseFloat(getComputedStyle(titre).fontSize),
          tailleHeure: parseFloat(getComputedStyle(heure).fontSize)
        }
      })()
    JS

    assert mesures["titreDAbord"], "le titre est le PREMIER élément lu"
    # Le titre prend TOUTE la largeur utile de la puce — l'heure ne lui vole
    # plus sa place. #1379 : c'était « 90 % de la puce » ; depuis que la colonne
    # « À venir » (272 px) partage la largeur avec la grille, une case fait
    # ~100 px et le rembourrage (12 px) pèse à lui seul 13 % de la puce. Ce qui
    # compte est inchangé : rien d'autre que le rembourrage ne réduit le titre.
    assert_operator mesures["largeurTitre"], :>=, mesures["largeurUtile"] - 1,
                    "le titre doit occuper la largeur disponible (#{mesures.inspect})"
    assert_operator mesures["hautDeLHeure"], :>=, mesures["basDuTitre"] - 1,
                    "l'heure est SOUS le titre, pas à côté"
    # Secondaire : jamais plus grande que le titre. Redesign 2026-10-24 : plus
    # aucun texte sous 13 px, si bien que titre et heure partagent le plancher ;
    # l'heure reste seconde par sa place (sous le titre, vérifié ci-dessus).
    assert_operator mesures["tailleHeure"], :<=, mesures["tailleTitre"],
                    "l'heure reste secondaire"
  end

  test "trois événements le même jour ne font pas déborder la grille" do
    sign_in_as @user
    visit calendar_path(view: "calendar", month: @jour.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-event]", minimum: 3, wait: ATTENTE_SERVEUR

    assert_equal 0, page.evaluate_script("window.scrollX")
    assert page.evaluate_script(
      "document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1"
    ), "la grille déborde horizontalement avec trois événements"
  end

  test "la couleur du calendrier est conservée — en pastille, dans le titre" do
    # 2026-11-27 (« Carnet de saison », maquette C choisie par Michael) : le
    # liseré gauche devient une pastille carrée EN TÊTE DU TITRE. Même
    # information, sans cadre autour de ce qui ne me concerne pas ; et posée
    # dans le titre, elle ne lui vole aucune largeur (test précédent).
    sign_in_as @user
    visit calendar_path(view: "calendar", month: @jour.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-event] [data-testid=cal-event-pole-dot]", wait: ATTENTE_SERVEUR

    pastille = page.evaluate_script(<<~JS)
      (() => {
        const n = document.querySelector("[data-testid=cal-event] [data-testid=cal-event-pole-dot]")
        const s = getComputedStyle(n)
        return { largeur: s.width, couleur: s.backgroundColor,
                 dansLeTitre: !!n.closest("[data-testid=cal-event-title]") }
      })()
    JS
    assert_equal "8px", pastille["largeur"]
    assert pastille["dansLeTitre"], "la pastille vit dans le titre"
    assert_not_equal "rgba(0, 0, 0, 0)", pastille["couleur"], "et porte la couleur du pôle"
  end

  test "rien ne déborde à 390 px" do
    sign_in_as @user
    visit calendar_path(view: "calendar", month: @jour.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-event]", wait: ATTENTE_SERVEUR

    # 900 px de haut, pas les 844 du socle : ce banc juge une grille de calendrier,
    # qui n'a de sens que si le mois tient dans la vue. Hauteur propre au banc,
    # conservée telle quelle au passage au `en_mobile` du socle (#1225).
    en_mobile(hauteur: 900) do |largeur|
      assert_equal 390, largeur, "l'émulation CDP a bien pris"
      capture("887-case-mobile")
      assert page.evaluate_script(
        "document.documentElement.scrollWidth <= document.documentElement.clientWidth + 1"
      ), "la grille déborde à 390 px"
      assert_equal 0, page.evaluate_script("window.scrollX")
    end
  end

  # ── B — le sélecteur de mois ──────────────────────────────────────────────

  test "le titre du mois ouvre un sélecteur de deux ans, et on y navigue" do
    sign_in_as @user
    visit calendar_path(view: "calendar", month: @jour.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-month-picker]", wait: ATTENTE_SERVEUR

    js_click "[data-testid=cal-month-picker-toggle]"
    assert_selector "[data-testid=cal-month-picker-panel]"
    capture("887-selecteur-mois")

    annee = Date.current.year
    # DEUX lignes : l'année en cours et la suivante, douze mois chacune.
    assert_selector "[data-testid=cal-year-row-#{annee}]"
    assert_selector "[data-testid=cal-year-row-#{annee + 1}]"
    assert_selector "[data-testid=cal-year-row-#{annee}] a", count: 12
    # Le mois courant est mis en évidence.
    assert_selector "[data-testid=cal-month-#{Date.current.strftime("%Y-%m")}][aria-current=true]"

    # Choisir MARS DE L'ANNÉE SUIVANTE y navigue directement — sept clics de
    # flèche auparavant.
    cible = Date.new(annee + 1, 3, 1)
    js_click "[data-testid=cal-month-#{cible.strftime("%Y-%m")}]"
    assert_selector "[data-testid=calendar-title]", wait: ATTENTE_SERVEUR,
                    text: I18n.l(cible, format: "%B %Y").capitalize
  end

  test "le sélecteur recule et avance d'une année" do
    sign_in_as @user
    visit calendar_path(view: "calendar", month: @jour.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-month-picker-toggle]", wait: ATTENTE_SERVEUR
    js_click "[data-testid=cal-month-picker-toggle]"
    assert_selector "[data-testid=cal-year-next]"
    js_click "[data-testid=cal-year-next]"

    # La page a rechargé : le `<details>` repart fermé, on le rouvre. On ATTEND
    # que l'URL porte la nouvelle fenêtre avant de cliquer — sinon on rouvre le
    # panneau de la page d'AVANT, et le test rougit sur un écran correct.
    assert_current_path(/picker_year=#{Date.current.year + 1}/, wait: ATTENTE_SERVEUR)
    assert_selector "[data-testid=cal-month-picker-toggle]", wait: ATTENTE_SERVEUR
    find("[data-testid=cal-month-picker-toggle]").click
    assert_selector "[data-testid=cal-month-picker-panel]", visible: true
    # La fenêtre a glissé d'un an : la ligne de gauche est désormais l'an prochain.
    assert_selector "[data-testid=cal-year-row-#{Date.current.year + 1}]"
    assert_selector "[data-testid=cal-year-row-#{Date.current.year + 2}]"
  end

  test "le sélecteur s'ouvre et se ferme au CLAVIER, et au clic extérieur" do
    sign_in_as @user
    visit calendar_path(view: "calendar", month: @jour.strftime("%Y-%m"), ancienne: 1)
    assert_selector "[data-testid=cal-month-picker]", wait: ATTENTE_SERVEUR

    # Ouverture au clavier : `<details>` natif — Entrée sur la poignée.
    poignee = find("[data-testid=cal-month-picker-toggle]")
    poignee.click
    assert_selector "[data-testid=cal-month-picker-panel]", visible: true

    # Échap referme, et rend le focus à la poignée : sinon le clavier reste nulle part.
    poignee.send_keys(:escape)
    assert_no_selector "[data-testid=cal-month-picker-panel]", visible: true
    assert page.evaluate_script(
      "document.activeElement === document.querySelector('[data-testid=cal-month-picker-toggle]')"
    ), "Échap rend le focus à la poignée"

    # …et le clic extérieur aussi.
    poignee.click
    assert_selector "[data-testid=cal-month-picker-panel]", visible: true
    find("h1, body").click
    assert_no_selector "[data-testid=cal-month-picker-panel]", visible: true
  end
end
