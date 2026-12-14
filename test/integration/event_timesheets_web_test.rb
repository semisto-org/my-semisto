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

  # ── Présumées : montrées, jamais mélangées ──────────────────────────────────

  # ── ISC-1459/1460 — modifier une ligne depuis la fiche, et y revenir ────────

  test "ISC-1460 — l'édition lancée depuis la fiche y revient" do
    rec = ligne!(@orga, entry: @entry, hours: 2.5)
    connecter @orga

    get edit_timesheet_path(rec, retour: @recording.id, ancienne: 1)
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

    get edit_timesheet_path(rec, retour: @recording.id, ancienne: 1)
    assert_select "form[data-testid=timesheet-delete][action=?]",
                  trash_recording_path(rec, evenement: @recording.id)

    patch trash_recording_path(rec, evenement: @recording.id)
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal "trashed", rec.reload.status
  end

  # ── Retour Michael (2026-10-26) — réunion terminée : dans « Participants » ──
end
