require "application_system_test_case"

# Phase 6b.2 — reporting NON financier d'Academio. Un membre GRANTÉ ouvre l'onglet
# Reporting et voit les agrégats hub + le tableau par activité (chiffres tabulaires,
# palette loam/plum). Captures desktop + mobile pour la PR.
class AcademioReportingTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    InterfaceGrant.create!(user: @user, interface: "academio", hub: @hub)

    @activity = @hub.projects.create!(name: "Formation forêt-jardin", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    schedule = @activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording

    cat = Recording.compose!(bucket: @activity, creator: @user, parent: list,
                             recordable: ParticipantCategory.new(label: "Standard", quota: 12), title: "Standard")
    s1 = compose_session(schedule, "Session 1 — Design", 3.days.from_now.change(hour: 9))
    compose_session(schedule, "Session 2 — Plantation", 10.days.from_now.change(hour: 9))
    alice = compose_participant(list, cat, "Alice", "Dupont")
    compose_participant(list, cat, "Bob", "Martin")
    compose_participant(list, cat, "Chloé", "Nguyen")
    Attendance.create!(schedule_entry: s1.recordable, participant: alice.recordable, present: true)
  end

  test "consulter le reporting Academio du hub" do
    sign_in_as @user

    visit academio_reporting_path
    assert_selector "[data-testid=academio-tab-reporting][aria-current=page]"
    assert_selector "[data-testid=academio-subtab-filling][aria-current=page]", text: "Remplissage"
    assert_selector "[data-testid=reporting-totals]"
    assert_selector "[data-testid=reporting-row]", minimum: 1
    assert_text "Formation forêt-jardin"
    # inscrits = 3, quota = 12 → remplissage 25 %
    assert_selector "[data-testid=reporting-fill-rate]", text: /25\s*%/
    # Refonte, étape 6 — l'argent vit dans Argent ; la note y renvoie.
    assert_selector "[data-testid=reporting-money-link]"

    screenshot_responsive("academio-reporting")
  end

  private

  def compose_session(schedule, title, starts_at)
    Recording.compose!(bucket: @activity, creator: @user, parent: schedule,
                       recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: starts_at + 2.hours),
                       title: title)
  end

  def compose_participant(list, category, first, last)
    contact = @hub.contacts.create!(kind: "person", first_name: first, last_name: last)
    Recording.compose!(bucket: @activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, participant_category: category.recordable,
                                                   status: "registered", source: "manual"),
                       title: contact.display_name)
  end
end
