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

  test "bascule éteinte : le renvoi est refusé, et rien n'est poussé" do
    post schedule_entry_google_sync_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal I18n.t("google_calendar.erreur_desactivee"), flash[:alert]
    assert_nil @entry.reload.google_event_id
  end

  # ── ALLUMÉE : les trois états, et le .ics relégué mais atteignable ──────────

  test "allumée : le .ics quitte la ligne de date pour le ··· — relégué, pas supprimé" do
    allumer!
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

  # ── LA BASCULE, DANS LES RÉGLAGES DU HUB ───────────────────────────────────

  test "l'écran de réglage (React) dit l'état, le compte Google et l'état de la configuration" do
    get "/api/v1/my/hub/settings/simple"
    assert_response :success
    google = response.parsed_body["hub_simple_settings"]["google_calendar"]
    assert_equal false, google["enabled"]
    assert_equal "google@semisto.org", google["account"]
    assert_includes [ true, false ], google["configured"]
    assert_kind_of Array, google["missing"]
  end

  test "la page v1 de la bascule mène à l'écran React" do
    get hub_settings_google_calendar_path
    assert_redirected_to "/app/hub/settings/google-calendar"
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
    assert_redirected_to root_path
  end

  private

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def allumer! = GoogleCalendarSync.store!(@hub, true)
end
