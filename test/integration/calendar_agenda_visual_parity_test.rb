require "test_helper"

# Parité visuelle du CALENDRIER — la vue par défaut et le registre de l'agenda,
# relevés au `getComputedStyle` sur le vrai Basecamp le 2026-08-03, viewport
# 616×757 (Reference/Basecamp/VISUAL-SPEC.md §12).
#
# Deux griefs, tenus par les mêmes chiffres.
#
# Le premier était un DÉFAUT : ouvrir leur outil Calendar donne
# `div.calendar-agenda__list` — une liste de jours, la grille de mois vivant
# derrière le sélecteur de vue. **Terranova DIVERGE là-dessus depuis #769**
# (décision Michael du 2026-08-20, VISUAL-SPEC §12 annotée) : notre défaut est
# la GRILLE mensuelle. La mesure Basecamp reste vraie, on ne la falsifie pas —
# c'est le choix produit qui s'en écarte. Ce que ces tests gardent désormais :
# le défaut est UNIQUE (un seul endroit, les deux calendriers), c'est la grille,
# et l'agenda reste joignable à la demande. Depuis le 2026-10-29, le calendrier
# de projet renvoie au calendrier du hub : c'est lui que ces tests mesurent.
#
# Le second est un REGISTRE : leur agenda n'a pas de cadre (le seul séparateur
# est le `border-top` de la ligne de jour), son en-tête de mois est un 24/700 à
# 16 px du bord, et un événement y est du TEXTE en 16/400 — pas une pastille
# semi-grasse de 14 px dans un `rounded-lg` qui se peint au survol.
class CalendarAgendaVisualParityTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    # Un événement DEMAIN, jamais aujourd'hui : la fenêtre porte ainsi les deux
    # cas que le relevé oppose — un jour peuplé et un jour vide.
    @demain = Date.current + 1
    Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: @demain.in_time_zone.change(hour: 10)),
                       title: "Comité de verger")
  end

  # ── Le défaut : la grille, pas l'agenda (divergence #769) ──────────────────

  test "le calendrier général a le même défaut, pas le sien" do
    get calendar_path(ancienne: 1)

    assert_select "[data-testid=calendar-grid]", 1,
      "un seul défaut pour les deux calendriers (CalendarBands::DEFAULT_CALENDAR_VIEW)"
    assert_select "[data-testid=calendar-agenda]", 0

    get calendar_path(view: "agenda", ancienne: 1)

    assert_select "[data-testid=calendar-agenda]", 1
    assert_select "[data-testid=calendar-grid]", 0
  end

  # L'invariant qui compte plus que la valeur du défaut : il n'y en a qu'UN, et
  # les deux calendriers le lisent au même endroit. Si quelqu'un rebascule la
  # constante un jour, ce test le suit sans mentir — ce qu'il refuse, c'est que
  # les deux écrans se mettent à diverger.
  test "les deux calendriers partagent le même défaut, quel qu'il soit" do
    attendu = CalendarBands::DEFAULT_CALENDAR_VIEW
    grille  = attendu == "calendar"

    get calendar_path(ancienne: 1)
    assert_select "[data-testid=calendar-grid]", grille ? 1 : 0
    assert_select "[data-testid=calendar-agenda]", grille ? 0 : 1
  end

  # La liste blanche tient : une vue inconnue retombe sur le DÉFAUT, elle ne
  # rend pas du vide.
  test "une vue inconnue retombe sur le défaut" do
    get calendar_path(view: "zorglub", ancienne: 1)
    assert_select "[data-testid=calendar-grid]", 1
    assert_select "[data-testid=calendar-agenda]", 0
  end

  # La bascule ne change pas d'URL — elle change de vue sélectionnée. Et son
  # bouton « Agenda » doit POSER `view=agenda` : depuis que le défaut est la
  # grille, un lien qui retire le paramètre ramène là d'où l'on vient.
  test "la bascule montre Calendrier sélectionné sans qu'on ait rien demandé" do
    get calendar_path(ancienne: 1)

    assert_select "[data-testid=view-calendar][aria-selected=true]", 1
    assert_select "[data-testid=view-agenda][aria-selected=false]", 1
    lien = css_select("[data-testid=view-agenda]").first
    assert_includes lien["href"].to_s, "view=agenda",
      "sans ce paramètre, « Agenda » renverrait sur la grille"
  end

  # …et l'aller-retour marche dans l'AUTRE sens : depuis l'agenda, « Calendrier »
  # ramène bien à la grille. Les deux calendriers, parce que ce sont deux vues
  # distinctes qui construisent chacune leurs `href`.
  test "depuis l'agenda, le bouton Calendrier ramène à la grille" do
    [ [ calendar_path(view: "agenda", ancienne: 1), "calendar-grid" ] ].each do |chemin, grille|
      get chemin
      assert_select "[data-testid=view-agenda][aria-selected=true]", 1
      lien = css_select("[data-testid=view-calendar]").first
      assert_includes lien["href"].to_s, "view=calendar"

      get lien["href"].to_s
      assert_select "[data-testid=#{grille}]", 1, "l'aller-retour Agenda → Calendrier doit marcher"
      assert_select "[data-testid=calendar-agenda]", 0
    end
  end

  # ── Le registre, chiffre par chiffre ───────────────────────────────────────
  #
  # Ces tests mesurent l'AGENDA, pas le défaut : ils le demandent donc
  # explicitement (`view: "agenda"`) depuis #769. Le relevé Basecamp qu'ils
  # gardent est inchangé — seul le chemin pour atteindre l'écran mesuré l'est.

  # §12 : le SEUL séparateur de l'agenda est le `border-top` de la ligne de jour.
  # Le nôtre empilait un `rounded-xl border border-loam-200 bg-white` par-dessus.
  test "l'agenda n'a pas de cadre" do
    get calendar_path(view: "agenda", month: @demain.strftime("%Y-%m"), ancienne: 1)

    conteneur = css_select("[data-testid=calendar-agenda]").first
    classes = conteneur["class"].to_s
    assert_not_includes classes, "rounded", "leur agenda n'est pas une carte"
    assert_not_includes classes, "border", "aucune bordure périphérique"
    assert_not_includes classes, "bg-", "aucun fond propre"
  end
end
