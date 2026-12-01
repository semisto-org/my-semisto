require "test_helper"

# ISC-1457→1460 — « HEURES POINTÉES » SUR LA FICHE D'UN ÉVÉNEMENT.
#
# Le ménage du calendrier (2026-09-21) : des doublons hérités de l'import
# Notion, des fiches vides, et aucun moyen de savoir ce qui était accroché
# dessous avant de jeter. Ce que ce banc tient :
#   • le bloc se rend pour TOUT lecteur de la fiche — pas seulement un
#     organisateur, pas seulement une réunion ;
#   • rattachées et présumées ne se mélangent jamais, et le total ne compte que
#     les premières ;
#   • « Modifier » ne s'offre que sur SES PROPRES lignes (le contrôleur ne laisse
#     passer qu'elles) et ramène sur la fiche après enregistrement ;
#   • un événement à venir et vide ne porte aucun bloc.
class EventTimesheetsWebTest < ActionDispatch::IntegrationTest
  setup do
    @orga = users(:one)      # admin du hub
    @invite = users(:two)    # membre simple — borne les tests d'accès
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga,
                               time_tracking_enabled: true)
    [ @orga, @invite ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = evenement!("CA de rentrée")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @invite.id ])
  end

  def evenement!(titre, debut: 7.days.ago.change(hour: 9, min: 30))
    Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: debut, ends_at: debut + 150.minutes),
                       title: titre)
  end

  def ligne!(personne, entry: nil, jour: nil, hours: 2.5, note: nil, km: 0)
    Timesheet.compose_for!(project: @project, creator: personne,
                           sheet: Timesheet.new(user: personne, worked_on: jour || @entry.group_timesheet_day,
                                                hours: hours, description: note, kilometers: km,
                                                schedule_entry: entry))
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # ── Le bloc, et pour qui ────────────────────────────────────────────────────

  test "ISC-1457 — la fiche liste les lignes rattachées, avec leur total" do
    ligne!(@orga, entry: @entry, hours: 2.5, note: "CA de rentrée", km: 12)
    ligne!(@invite, entry: @entry, hours: 1.5)
    connecter @orga

    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=event-timesheets-section]"
    assert_select "[data-testid=event-timesheet-row]", 2
    assert_select "[data-testid=event-timesheets-count]", text: /4 h/
    assert_select "[data-testid=event-timesheet-km]", text: /12/
    assert_select "[data-testid=event-timesheets-empty]", false
  end

  test "ISC-1457 — un simple participant, non organisateur, voit le bloc" do
    ligne!(@orga, entry: @entry)
    connecter @invite

    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=event-timesheet-row]", 1
    # … et le geste de pointage collectif, lui, reste fermé : deux surfaces
    # distinctes, deux règles distinctes.
    assert_select "[data-testid=group-timesheets-open]", false
  end

  test "ISC-1457 — un événement PASSÉ et vide le dit, au lieu de se taire" do
    connecter @orga

    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=event-timesheets-empty]"
    assert_select "[data-testid=event-timesheets-delete-hint]"
  end

  test "ISC-1457 — un événement À VENIR et vide ne porte aucun bloc" do
    futur = evenement!("Chantier participatif", debut: 10.days.from_now.change(hour: 9))
    connecter @orga

    get schedule_entry_path(futur)
    assert_response :success
    assert_select "[data-testid=event-timesheets-section]", false
  end

  # ── Présumées : montrées, jamais mélangées ──────────────────────────────────

  test "ISC-1458 — les présumées ont leur bloc, hors du total" do
    ligne!(@orga, entry: @entry, hours: 2.5)
    ligne!(@invite, hours: 8, note: "tout autre chose")
    connecter @orga

    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=event-timesheet-row]", 1
    assert_select "[data-testid=event-timesheet-presumed-row]", 1
    assert_select "[data-testid=event-timesheets-presumed-hint]"
    # 2,5 h et non 10,5 h : une présomption ne s'additionne pas à un fait.
    assert_select "[data-testid=event-timesheets-count]", text: /2,5 h/
  end

  # ── ISC-1459/1460 — modifier une ligne depuis la fiche, et y revenir ────────

  test "ISC-1459 — « Modifier » ne s'offre que sur ses propres lignes" do
    ligne!(@invite, entry: @entry)
    connecter @orga

    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=event-timesheet-row]", 1
    assert_select "[data-testid=event-timesheet-edit]", false

    connecter @invite
    get schedule_entry_path(@recording)
    assert_select "[data-testid=event-timesheet-edit]", 1
  end

  test "ISC-1460 — l'édition lancée depuis la fiche y revient" do
    rec = ligne!(@orga, entry: @entry, hours: 2.5)
    connecter @orga

    get edit_timesheet_path(rec, retour: @recording.id)
    assert_response :success
    assert_select "input[name=retour][value=?]", @recording.id.to_s

    patch timesheet_path(rec), params: { retour: @recording.id,
                                         timesheet: { worked_on: @entry.group_timesheet_day.to_s, hours: "3",
                                                      billable: "1", description: "corrigé" } }
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal 3.0, rec.reload.recordable.hours
  end

  test "ISC-1460 — un retour qui ne se résout pas retombe sur « Mes heures »" do
    rec = ligne!(@orga, entry: @entry)
    connecter @orga

    patch timesheet_path(rec), params: { retour: "999999",
                                         timesheet: { worked_on: @entry.group_timesheet_day.to_s, hours: "3",
                                                      billable: "1" } }
    assert_redirected_to my_timesheets_path
  end

  test "ISC-1460 — le retour ne peut pas désigner un événement d'un autre hub" do
    autre_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @orga, hub: autre_hub) { |m| m.role = "admin" }
    autre_projet = Project.create!(hub: autre_hub, name: "Là-bas", kind: "circle", creator: @orga)
    autre_cal = autre_projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    loin = Recording.compose!(bucket: autre_projet, creator: @orga, parent: autre_cal,
                              recordable: ScheduleEntry.new(starts_at: 3.days.ago), title: "Hors hub")

    rec = ligne!(@orga, entry: @entry)
    connecter @orga # hub courant : @hub

    patch timesheet_path(rec), params: { retour: loin.id,
                                         timesheet: { worked_on: @entry.group_timesheet_day.to_s, hours: "3",
                                                      billable: "1" } }
    assert_redirected_to my_timesheets_path
  end

  test "supprimer depuis l'édition lancée de la fiche y revient aussi" do
    rec = ligne!(@orga, entry: @entry)
    connecter @orga

    get edit_timesheet_path(rec, retour: @recording.id)
    assert_select "form[data-testid=timesheet-delete][action=?]",
                  trash_recording_path(rec, evenement: @recording.id)

    patch trash_recording_path(rec, evenement: @recording.id)
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal "trashed", rec.reload.status
  end

  # ── Retour Michael (2026-10-26) — réunion terminée : dans « Participants » ──

  test "réunion terminée : les heures rattachées vivent sur la ligne de chaque participant" do
    @entry.update!(meeting_started_at: @entry.starts_at, meeting_ended_at: @entry.starts_at + 2.hours)
    ligne!(@orga, entry: @entry, hours: 2, km: 12)
    connecter @orga

    get schedule_entry_path(@recording)
    assert_response :success
    # Plus de liste séparée : la ligne de l'organisateur porte ses heures…
    assert_select "[data-testid=event-timesheets-linked]", false
    assert_select "[data-testid=meeting-participant][data-user-id='#{@orga.id}'] [data-testid=event-timesheet-row]" do
      assert_select "[data-testid=event-timesheet-km]", text: /12/
      # « Modifier » rendu côté requête pour SA ligne (data-mine posé).
      assert_select "[data-testid=event-timesheet-edit]", 1
    end
    assert_select "[data-testid=meeting-participant][data-user-id='#{@orga.id}'] [data-testid=event-timesheet-row][data-mine]"
    # … celle de l'invité, qui n'a rien pointé, le dit.
    assert_select "[data-testid=meeting-participant][data-user-id='#{@invite.id}'] [data-testid=meeting-participant-no-hours]"
    assert_select "[data-testid=meeting-participants] [data-testid=event-timesheets-count]", text: /2 h/
    # Aucune présumée : la section de bas de page ne se rend pas.
    assert_select "[data-testid=event-timesheets-section]", false
  end

  test "réunion terminée : la ligne d'autrui ne se marque pas comme sienne, et les présumées gardent leur bloc" do
    @entry.update!(meeting_started_at: @entry.starts_at, meeting_ended_at: @entry.starts_at + 2.hours)
    ligne!(@orga, entry: @entry, hours: 2)
    ligne!(@invite, hours: 1) # même projet, même jour, sans rattachement
    connecter @invite

    get schedule_entry_path(@recording)
    assert_response :success
    assert_select "[data-testid=meeting-participant][data-user-id='#{@orga.id}'] [data-testid=event-timesheet-row]:not([data-mine])"
    assert_select "[data-testid=event-timesheets-section]"
    assert_select "[data-testid=event-timesheet-presumed-row]", 1
    assert_select "[data-testid=event-timesheet-row]", 1
  end
end
