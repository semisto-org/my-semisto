require "application_system_test_case"

# Phase 12 T1 — le cycle de vie MANUEL d'une réunion, au navigateur (ISC-818/D9/
# D14) : l'organisateur démarre depuis la fiche → bandeau « En réunion depuis… »
# → « Terminer la réunion » ouvre la MODALE de confirmation (<dialog> natif) →
# confirmation → badge « Terminée » et horodatages. Sert aussi de banc de
# captures pour la PR (avant / pendant / modale / après).
class MeetingLifecycleTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @user, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    type = @hub.meeting_types.create!(name: "Semisto Day", description: "un par trimestre")
    @recording = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.hours.from_now, meeting_type: type),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @user.id ])
    sign_in_as @user
  end

  test "démarrer → bandeau → terminer via la modale de confirmation → horodatages" do
    visit schedule_entry_path(@recording)

    # AVANT — le type s'affiche, le bouton de démarrage est là, pas de bandeau.
    assert_selector "[data-testid=event-meeting-type]", text: "Semisto Day"
    assert_selector "[data-testid=meeting-start]"
    assert_no_selector "[data-testid=meeting-banner]"
    screenshot_fullpage("reunions-t1-avant")

    # DÉMARRER (D9 — geste manuel d'un organisateur).
    js_submit "[data-testid=meeting-start]"
    assert_selector "[data-testid=meeting-banner]"
    assert_selector "[data-testid=meeting-running-since]", text: /En réunion depuis/
    assert_eventually(false) { @entry.reload.meeting_started_at.nil? }
    screenshot_fullpage("reunions-t1-pendant")

    # TERMINER — la modale de confirmation (D14 : <dialog>, jamais confirm()).
    wait_for_stimulus("modal")
    js_click "[data-testid=meeting-end]"
    assert_selector "dialog[data-testid=meeting-end-modal][open]", text: "Terminer la réunion ?"
    assert_selector "dialog[data-testid=meeting-end-modal][open]",
                    text: "La page repasse en mode normal"
    page.save_screenshot(Rails.root.join("tmp", "screenshots", "reunions-t1-modale.png").to_s)

    js_submit "[data-testid=meeting-end-confirm]"

    # APRÈS — badge « Terminée », horodatages, plus ni bandeau ni bouton.
    assert_selector "[data-testid=meeting-ended-badge]", text: "Terminée"
    assert_selector "[data-testid=meeting-ended-times]", text: /Réunion terminée — de \d{2}:\d{2} à \d{2}:\d{2}/
    assert_no_selector "[data-testid=meeting-banner]"
    assert_no_selector "[data-testid=meeting-start]"
    assert_eventually(false) { @entry.reload.meeting_ended_at.nil? }
    screenshot_fullpage("reunions-t1-apres")
  end
end
