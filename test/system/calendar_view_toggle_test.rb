require "application_system_test_case"

# Bascule Calendrier / Agenda (parité Basecamp art. 1120, G2) — sur les DEUX écrans :
# le calendrier général (calendar/index) et le Schedule projet (schedules/show).
# « Calendrier » = la grille ; « Agenda » = la liste chronologique. État persistant
# via le param URL ?view=agenda. Aucune donnée dupliquée : l'agenda général dérive de
# @items_by_day, l'agenda projet réutilise la liste des entrées.
#
# #580 avait mis l'AGENDA par défaut (parité VISUAL-SPEC.md §12) ; #769 l'a
# rebasculé sur la GRILLE — divergence assumée, décision Michael du 2026-08-20.
# Ces deux tests mesurent la BASCULE, pas le défaut : ils nomment donc les deux
# vues explicitement et traversent les deux renversements sans changer. Le
# défaut, lui, est tenu par test/integration/calendar_agenda_visual_parity_test.rb.
class CalendarViewToggleTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub # = current_hub par défaut
    @project = Project.create!(hub: @hub, name: "Cursus 2026-2027", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  def add_event(title:, starts_at:, ends_at: nil, location: nil)
    Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, location: location),
      title: title)
  end

  # ── Calendrier général ─────────────────────────────────────────────────────

  test "le calendrier général bascule de la grille à l'agenda via ?view" do
    add_event(title: "Atelier greffe",
              starts_at: Date.current.beginning_of_month.change(day: 14, hour: 10))
    sign_in_as @user

    # Vue Calendrier (demandée) : grille visible, agenda absent, bascule présente.
    visit calendar_path(month: Date.current.strftime("%Y-%m"), view: "calendar", ancienne: 1)
    assert_selector "[data-testid=calendar-view-toggle]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=calendar-grid]"
    assert_no_selector "[data-testid=calendar-agenda]"
    screenshot_responsive("g2-general-calendar-view")

    # Vue Agenda : liste chronologique visible, grille absente, événement listé.
    visit calendar_path(month: Date.current.strftime("%Y-%m"), view: "agenda", ancienne: 1)
    assert_selector "[data-testid=calendar-agenda]", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=calendar-grid]"
    assert_selector "[data-testid=agenda-event]", text: "Atelier greffe"
    screenshot_responsive("g2-general-agenda-view")
  end

  # ── Schedule projet ────────────────────────────────────────────────────────
end
