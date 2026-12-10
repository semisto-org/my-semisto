require "application_system_test_case"

# Phase 6b (parité Academy, inc. 4) — logistique d'événement (RDV, hébergement,
# repas, à emporter, animateurs) dans le composer. Capture desktop + mobile.
class ScheduleLogisticsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Formation taille douce", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  test "the event composer exposes a logistics section" do
    sign_in_as @user
    visit new_schedule_schedule_entry_path(@schedule, ancienne: 1)
    assert_selector "[data-testid=logistics-section]"
    # Ouvrir la section <details> (clic summary peu fiable sous selenium → open=true).
    page.execute_script("document.querySelector('[data-testid=\"logistics-section\"]').open = true")
    assert_selector "[data-testid=meeting-point]", visible: true
    assert_selector "[data-testid=packing-list]", visible: true
    assert_selector "[data-testid=session-facilitators-field]", visible: true
    screenshot_fullpage("schedule-logistics")
  end
end
