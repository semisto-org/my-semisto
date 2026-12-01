require "test_helper"

# G1 Phase 14 (ISC-1085/1086, #1172) — L'ÉTAT VISIBLE, LA BASCULE, ET LE `.ics`
# QUI RESTE ATTEIGNABLE.
#
# Ce que ce banc garde, et qui est la promesse de non-régression de la tranche :
# BASCULE ÉTEINTE, la fiche est EXACTEMENT celle d'avant — pas une ligne de
# plus, et « Ajouter à mon agenda » à sa place d'origine. Allumée, la ligne
# d'état apparaît (trois cas), le `.ics` descend dans le ··· sans disparaître, et
# le renvoi est réservé aux organisateurs.
class GoogleCalendarWebTest < ActionDispatch::IntegrationTest
  setup do
    @organisateur = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination écran", kind: "circle",
                               creator: @organisateur, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organisateur).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organisateur, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.days.from_now,
                                                                  location: "Les 4 Sources"),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organisateur.id ])
    connecter(@organisateur)
  end

  # ── ÉTEINTE : rien ne change ────────────────────────────────────────────────

  test "bascule éteinte : aucune ligne d'état, et le .ics est à sa place d'origine" do
    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=google-sync-state]", 0
    assert_select "[data-testid=event-add-to-calendar]"
    assert_select "[data-testid=google-sync-resend]", 0
  end

  test "bascule éteinte : le renvoi est refusé, et rien n'est poussé" do
    post schedule_entry_google_sync_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal I18n.t("google_calendar.erreur_desactivee"), flash[:alert]
    assert_nil @entry.reload.google_event_id
  end

  # ── ALLUMÉE : les trois états, et le .ics relégué mais atteignable ──────────

  test "allumée, jamais poussé : « Pas encore synchronisé »" do
    allumer!
    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=google-sync-state][data-state=pending]"
    assert_select "[data-testid=google-sync-state]", text: /Pas encore synchronisé/
  end

  test "allumée, poussé : « Dans Google Agenda » et un lien vers l'événement" do
    allumer!
    @entry.update_columns(google_event_id: "google-event-1")
    get schedule_entry_path(@recording)
    assert_select "[data-testid=google-sync-state][data-state=synced]"
    assert_select "[data-testid=google-sync-link]"
  end

  test "allumée, en échec : la phrase française ET le geste à refaire — jamais un slug anglais" do
    allumer!
    @entry.update_columns(google_sync_failed_at: Time.current, google_sync_error: "403 PERMISSION_DENIED")
    get schedule_entry_path(@recording)
    assert_select "[data-testid=google-sync-state][data-state=failed]"
    assert_select "[data-testid=google-sync-state]", text: /La synchronisation Google a échoué/
    assert_select "[data-testid=google-sync-state]", text: /Renvoyer vers Google Agenda/
    assert_no_match(/PERMISSION_DENIED/, response.body, "un slug anglais ne remonte jamais à l'écran")
  end

  test "allumée : le .ics quitte la ligne de date pour le ··· — relégué, pas supprimé" do
    allumer!
    get schedule_entry_path(@recording)
    assert_select "[data-testid=event-add-to-calendar]", 0, "sur la page, la pastille descend dans le menu"
    assert_select "[data-testid=event-add-to-calendar-menu]"
    # Et il MARCHE toujours : c'est le chemin de secours, pas une décoration.
    get ical_schedule_entry_path(@recording)
    assert_response :success
    assert_match(/BEGIN:VCALENDAR/, response.body)
  end

  test "allumée : la modale du calendrier garde SA pastille — elle n'a pas de ···" do
    allumer!
    get schedule_entry_path(@recording), headers: { "Turbo-Frame" => "modal" }
    assert_response :success
    assert_select "[data-testid=event-add-to-calendar]",
                  { count: 1 }, "reléguer dans un menu absent, c'est supprimer"
  end

  # ── LE RENVOI : aux organisateurs ──────────────────────────────────────────

  test "le renvoi est refusé à qui n'organise pas" do
    allumer!
    connecter(@autre)
    post schedule_entry_google_sync_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal I18n.t("google_calendar.erreur_organisateur"), flash[:alert]
  end

  test "allumée sans configuration Google : le renvoi le dit, sans nommer une variable à l'écran" do
    allumer!
    post schedule_entry_google_sync_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal I18n.t("google_calendar.erreur_non_configure"), flash[:alert]
    assert_no_match(/GOOGLE_MEET_/, flash[:alert].to_s)
  end

  test "le menu ··· n'offre le renvoi qu'aux organisateurs" do
    allumer!
    get schedule_entry_path(@recording)
    assert_select "[data-testid=google-sync-resend]"

    connecter(@autre)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=google-sync-resend]", 0
  end

  # ── LA BASCULE, DANS LES RÉGLAGES DU HUB ───────────────────────────────────

  test "l'écran de réglage dit l'état, le compte Google et l'état de la configuration" do
    get hub_settings_google_calendar_path
    assert_response :success
    assert_select "[data-testid=google-calendar-state]", text: /Éteinte/
    assert_select "[data-testid=google-calendar-account]", text: /google@semisto\.org/
    assert_select "[data-testid=google-calendar-config]"
  end

  test "allumer puis éteindre, et le réglage tient — sans écraser les autres réglages du hub" do
    @hub.update!(settings: { "welcome_screen" => { "enabled" => true } })

    patch hub_settings_google_calendar_path, params: { hub: { google_calendar_sync: "1" } }
    assert_redirected_to hub_settings_google_calendar_path
    assert GoogleCalendarSync.enabled?(@hub.reload)
    assert WelcomeScreen.enabled?(@hub), "le jsonb est partagé : on merge, on n'écrase pas"

    patch hub_settings_google_calendar_path, params: { hub: { google_calendar_sync: "0" } }
    assert_not GoogleCalendarSync.enabled?(@hub.reload)
  end

  test "un membre non admin n'atteint pas la bascule" do
    connecter(@autre)
    get hub_settings_google_calendar_path
    assert_response :redirect
  end

  private

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def allumer! = GoogleCalendarSync.store!(@hub, true)
end
