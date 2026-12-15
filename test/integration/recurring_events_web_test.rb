require "test_helper"

# `view: "calendar"` sur le GET du calendrier : le chip de récurrence vit dans
# la liste « Prochains événements », sous la grille — laquelle est passée
# derrière le sélecteur de vue avec #580 (défaut = agenda, VISUAL-SPEC.md §12).
class RecurringEventsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  test "create a weekly recurring event and see RRULE in the iCal feed" do
    post schedule_schedule_entries_path(@schedule),
         params: { schedule_entry: { title: "Réunion équipe", starts_at: "2026-07-01T10:00", recurrence: "weekly" } }
    # La série, pas sa dernière occurrence : le premier mois d'occurrences
    # naît dans la même requête (2026-10-26).
    entry = Recording.where(recordable_type: "ScheduleEntry", title: "Réunion équipe")
                     .find { |r| r.recordable.series? }
    assert entry.recordable.recurring?

    # Calendrier unique (2026-12-15) : la série vit dans l'Agenda du hub, son flux est celui de ce calendrier.
    get ical_schedule_path(entry.parent)
    assert_match "RRULE:FREQ=WEEKLY", response.body
  end
end
