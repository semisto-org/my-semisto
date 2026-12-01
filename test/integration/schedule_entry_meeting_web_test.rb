require "test_helper"

# Phase 12 T1 — la fiche d'événement comme poste de réunion, côté web : le type
# (composer + fiche, ISC-810), le statut manuel réservé aux organisateurs avec
# ses affordances (bouton, bandeau, modale de confirmation — ISC-818/D9/D14) et
# les liens précédent/suivant du même type.
class ScheduleEntryMeetingWebTest < ActionDispatch::IntegrationTest
  setup do
    @organisateur = users(:one)
    @participant = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle",
                               creator: @organisateur, access: "all_access")
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organisateur).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organisateur, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: 2.days.from_now),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organisateur.id ])
    @entry.designate_participants!([ @participant.id ])
  end

  def connecte(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # ── Type de réunion (ISC-810/D1) ─────────────────────────────────────────────

  test "le composer offre les types existants, sans création ; le choix pose le type et la fiche l'affiche" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    connecte(@organisateur)
    get new_schedule_schedule_entry_path(@schedule)
    assert_select "[data-testid=meeting-type-row]"
    assert_select "[data-testid=meeting-type-select] option", text: "Semisto Day"
    assert_select "[data-testid=meeting-type-new]", count: 0
    assert_select "[data-testid=meeting-type-hint]"

    post schedule_schedule_entries_path(@schedule), params: {
      schedule_entry: { title: "Semisto Day — hiver",
                        starts_at: 90.days.from_now.strftime("%Y-%m-%dT%H:%M"),
                        meeting_type_id: type.id }
    }
    entry = Recording.where(recordable_type: "ScheduleEntry").order(:id).last.recordable
    assert_equal type, entry.meeting_type

    get schedule_entry_path(entry.recording)
    assert_select "[data-testid=event-meeting-type]", text: /Semisto Day/
  end

  test "sans type, la fiche n'en dit rien (D1 — affordance discrète)" do
    connecte(@organisateur)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=event-meeting-type]", count: 0
    assert_select "[data-testid=meeting-neighbors]", count: 0
  end

  test "liens précédent/suivant du même type, bornés au lecteur" do
    type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry.update!(meeting_type: type)
    ete = Recording.compose!(bucket: @project, creator: @organisateur, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: 90.days.ago, meeting_type: type),
                             title: "Semisto Day — été")
    hiver = Recording.compose!(bucket: @project, creator: @organisateur, parent: @schedule,
                               recordable: ScheduleEntry.new(starts_at: 90.days.from_now, meeting_type: type),
                               title: "Semisto Day — hiver")

    connecte(@participant)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-prev]", text: /Semisto Day — été/
    assert_select "[data-testid=meeting-next]", text: /Semisto Day — hiver/
    assert_select "[data-testid=meeting-prev][href=?]", schedule_entry_path(ete)
    assert_select "[data-testid=meeting-next][href=?]", schedule_entry_path(hiver)
  end

  # ── Statut manuel (ISC-818/D9/D14) ───────────────────────────────────────────

  test "l'organisateur voit « Démarrer la réunion », le simple participant non" do
    connecte(@organisateur)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-start]"

    connecte(@participant)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-start]", count: 0
  end

  test "démarrer puis terminer : bandeau, modale de confirmation, badge et horodatages" do
    connecte(@organisateur)
    post meeting_start_schedule_entry_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_not_nil @entry.reload.meeting_started_at

    follow_redirect!
    assert_select "[data-testid=meeting-banner]"
    assert_select "[data-testid=meeting-running-since]", text: /En réunion depuis/
    assert_select "[data-testid=meeting-end]", text: "Terminer la réunion"
    # D14 — la fin se CONFIRME dans une modale <dialog>, jamais un confirm() natif.
    assert_select "dialog[data-testid=meeting-end-modal]" do
      assert_select "h3", text: "Terminer la réunion ?"
      assert_select "[data-testid=meeting-end-confirm]"
    end
    # Le bouton de démarrage a disparu — la réunion est en cours.
    assert_select "[data-testid=meeting-start]", count: 0

    post meeting_end_schedule_entry_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_not_nil @entry.reload.meeting_ended_at

    follow_redirect!
    assert_select "[data-testid=meeting-banner]", count: 0
    assert_select "[data-testid=meeting-ended-badge]", text: "Terminée"
    assert_select "[data-testid=meeting-ended-times]", text: /Réunion terminée — de \d{2}:\d{2} à \d{2}:\d{2}/
  end

  test "pendant la réunion, le participant voit le bandeau mais pas « Terminer »" do
    @entry.start_meeting!(@organisateur)
    connecte(@participant)
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-banner]"
    assert_select "[data-testid=meeting-end]", count: 0
    assert_select "dialog[data-testid=meeting-end-modal]", count: 0
  end

  test "un POST forgé d'un non-organisateur est refusé — la garde tient sans le bouton" do
    connecte(@participant)
    post meeting_start_schedule_entry_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal I18n.t("flash.schedule_entries.meeting_organizers_only"), flash[:alert]
    assert_nil @entry.reload.meeting_started_at

    @entry.start_meeting!(@organisateur)
    post meeting_end_schedule_entry_path(@recording)
    assert_equal I18n.t("flash.schedule_entries.meeting_organizers_only"), flash[:alert]
    assert_nil @entry.reload.meeting_ended_at
  end

  test "une transition illégale redevient une phrase, rien ne bouge" do
    @entry.start_meeting!(@organisateur)
    premier = @entry.meeting_started_at

    connecte(@organisateur)
    post meeting_start_schedule_entry_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal I18n.t("flash.schedule_entries.meeting_wrong_state"), flash[:alert]
    assert_equal premier, @entry.reload.meeting_started_at
  end
end
