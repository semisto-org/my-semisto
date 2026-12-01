require "application_system_test_case"

# G1 Phase 14 (ISC-1085/1086, #1172) — LA BASCULE ET L'ÉTAT, AU NAVIGATEUR.
#
# Trois écrans, et pas un de plus : la bascule dans les réglages du hub, la
# ligne d'état sur la fiche d'un événement (les trois cas visibles), et le ···
# où le `.ics` s'est rangé à côté de « Renvoyer vers Google Agenda ».
#
# Google n'est JAMAIS appelé : aucun test de ce dépôt ne touche la vraie API.
# Sert aussi de banc de captures pour la PR (desktop + mobile).
class GoogleCalendarSyncTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @user, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @user).root_recording
    sign_in_as @user
  end

  test "la bascule du hub s'allume et s'éteint, et l'écran dit le compte Google" do
    visit hub_settings_google_calendar_path
    assert_text "Synchroniser les événements avec Google Agenda"
    assert_selector "[data-testid=google-calendar-state]", text: "Éteinte"
    assert_selector "[data-testid=google-calendar-account]", text: "google@semisto.org"
    screenshot_fullpage("google-calendar-reglage-eteint")

    # `js_submit` et pas un clic : sous trois workers, un clic synthétique se
    # perd par intermittence (parade maison du banc, cf. application_system_test_case).
    js_submit("[data-testid=google-calendar-toggle]")
    assert_selector "[data-testid=google-calendar-state]", text: "Allumée"
    assert GoogleCalendarSync.enabled?(@hub.reload)
    screenshot_fullpage("google-calendar-reglage-allume")

    js_submit("[data-testid=google-calendar-toggle]")
    assert_selector "[data-testid=google-calendar-state]", text: "Éteinte"
    assert_not GoogleCalendarSync.enabled?(@hub.reload)
  end

  test "la fiche d'un événement dit où en est son miroir Google" do
    entry = evenement!
    GoogleCalendarSync.store!(@hub, true)

    visit schedule_entry_path(entry.recording)
    assert_selector "[data-testid=google-sync-state]", text: "Pas encore synchronisé"
    screenshot_fullpage("google-calendar-fiche-en-attente")

    entry.update_columns(google_event_id: "un-identifiant-google")
    visit schedule_entry_path(entry.recording)
    assert_selector "[data-testid=google-sync-state]", text: "Dans Google Agenda"
    assert_selector "[data-testid=google-sync-link]"
    screenshot_fullpage("google-calendar-fiche-synchronise")

    entry.update_columns(google_sync_failed_at: Time.current, google_sync_error: "403 PERMISSION_DENIED")
    visit schedule_entry_path(entry.recording)
    assert_selector "[data-testid=google-sync-state]", text: "La synchronisation Google a échoué"
    assert_text "Renvoyer vers Google Agenda"
    assert_no_text "PERMISSION_DENIED"
    screenshot_fullpage("google-calendar-fiche-echec")
  end

  test "le ··· range le .ics à côté du renvoi — relégué, jamais supprimé" do
    entry = evenement!
    GoogleCalendarSync.store!(@hub, true)

    visit schedule_entry_path(entry.recording)
    assert_no_selector "[data-testid=event-add-to-calendar]", visible: :all
    js_click("[data-testid=overflow-trigger]", match: :first)
    assert_selector "[data-testid=event-add-to-calendar-menu]", text: "Ajouter à mon agenda"
    assert_selector "[data-testid=google-sync-resend]", text: "Renvoyer vers Google Agenda"
    screenshot_fullpage("google-calendar-menu")
  end

  private

  def evenement!
    recording = Recording.compose!(
      bucket: @project, creator: @user, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.from_now.change(hour: 9),
                                    ends_at: 2.days.from_now.change(hour: 11),
                                    location: "Les 4 Sources — grande salle"),
      title: "Semisto Day — automne"
    )
    entry = recording.recordable
    entry.designate_organizers!([ @user.id ])
    entry
  end
end
