require "test_helper"

# 2026-11-27 (Michael) - ouvert depuis la sidebar, le calendrier arrive sur le
# mois en cours SANS ses semaines déjà passées : la grille commence à la
# semaine courante. Un mois choisi (flèches, sélecteur, lien « Afficher les
# semaines passées ») s'affiche en entier.
class CalendarPastWeeksTest < ActionDispatch::IntegrationTest
  # Vendredi 27 novembre 2026 : la grille de novembre part du lundi 26 octobre,
  # la semaine courante du lundi 23 novembre. Quatre semaines sont passées.
  AUJOURDHUI = Time.zone.local(2026, 11, 27, 10, 0)

  setup do
    travel_to AUJOURDHUI
    sign_in_as users(:one)
    post switch_hub_path(hubs(:wallonie))
  end

  teardown { travel_back }

  test "sans mois dans l'URL, la grille commence à la semaine courante" do
    get calendar_path(view: "calendar", ancienne: 1)
    assert_response :success
    assert_select "[data-testid=day-cell-2026-11-22]", 0
    assert_select "[data-testid=day-cell-2026-10-26]", 0
    assert_select "[data-testid=day-cell-2026-11-23]", 1
    assert_select "[data-testid=day-cell-2026-12-06]", 1
    assert_select "[data-testid=cal-show-past-weeks][href=?]", calendar_path(view: "calendar", month: "2026-11", ancienne: 1),
                  text: "Afficher les 4 semaines passées"
  end

  test "le mois en cours choisi explicitement s'affiche en entier" do
    get calendar_path(view: "calendar", month: "2026-11", ancienne: 1)
    assert_select "[data-testid=day-cell-2026-10-26]", 1
    assert_select "[data-testid=day-cell-2026-11-22]", 1
    assert_select "[data-testid=cal-past-weeks-hidden]", 0
  end

  test "un autre mois reste entier" do
    get calendar_path(view: "calendar", month: "2026-10", ancienne: 1)
    assert_select "[data-testid=day-cell-2026-09-28]", 1
    assert_select "[data-testid=cal-past-weeks-hidden]", 0
  end

  test "un lundi, la semaine courante est la première, sans semaine en trop" do
    travel_to Time.zone.local(2026, 11, 2, 9, 0)
    get calendar_path(view: "calendar", ancienne: 1)
    assert_select "[data-testid=day-cell-2026-11-01]", 0
    assert_select "[data-testid=day-cell-2026-11-02]", 1
    assert_select "[data-testid=cal-show-past-weeks]", text: "Afficher la semaine passée"
  end

  test "la première semaine du mois ne masque rien" do
    travel_to Time.zone.local(2026, 12, 3, 9, 0)
    get calendar_path(view: "calendar", ancienne: 1)
    assert_select "[data-testid=day-cell-2026-11-30]", 1
    assert_select "[data-testid=cal-past-weeks-hidden]", 0
  end
end
