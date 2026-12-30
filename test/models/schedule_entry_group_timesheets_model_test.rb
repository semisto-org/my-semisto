require "test_helper"

# ISC-1448/1449 — LES LIGNES D'HEURES SAVENT DE QUELLE RÉUNION ELLES VIENNENT,
# et le lot se corrige AU MODÈLE — donc aussi par la console et par l'API,
# jamais seulement depuis l'écran.
#
# Ce qui se prouve ici :
#   • `compose_group_timesheets!` pose `schedule_entry_id` ;
#   • `group_timesheets_logged` retrouve les lignes par l'id, ET par le repli
#     (projet, jour, titre) pour celles d'avant la colonne — sans voler celles
#     d'une AUTRE réunion du même jour ;
#   • `update_group_timesheets!` met à jour / crée / met à la corbeille, tout ou
#     rien, et garde les mêmes gardes que le pointage.
class ScheduleEntryGroupTimesheetsModelTest < ActiveSupport::TestCase
  setup do
    @orga = users(:one)
    @invite = users(:two)
    @hub = hubs(:wallonie)
    @tiers = User.create!(email_address: "trois-1448@example.com", full_name: "Trois Aulne", password: "password")
    Membership.find_or_create_by!(user: @tiers, hub: @hub) { |m| m.role = "member" }
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga,
                               time_tracking_enabled: true)
    [ @orga, @invite, @tiers ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @entry = reunion_terminee!("CA de rentrée")
  end

  def reunion_terminee!(title, debut: 7.days.ago.change(hour: 9, min: 30))
    rec = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: debut, ends_at: debut + 150.minutes),
                             title: title)
    entry = rec.recordable
    entry.update!(meeting_started_at: debut, meeting_ended_at: debut + 150.minutes)
    entry.designate_organizers!([ @orga.id ])
    entry.designate_participants!([ @orga.id, @invite.id, @tiers.id ])
    entry
  end

  def a_la_main!(person, note: "CA de rentrée", entry: nil)
    Timesheet.compose_for!(project: @project, creator: person,
                           sheet: Timesheet.new(user: person, worked_on: @entry.group_timesheet_day,
                                                hours: 2.5, description: note, schedule_entry: entry))
  end

  def lignes = Timesheet.joins(:recording).where(recordings: { bucket_id: @project.id })

  # ── ISC-1448 — la colonne ───────────────────────────────────────────────────

  test "ISC-1448 — le pointage collectif rattache chaque ligne à la réunion" do
    recordings = @entry.compose_group_timesheets!(by: @orga, hours: 2.5, description: "CA de rentrée",
                                                  people: [ { user_id: @invite.id }, { user_id: @tiers.id } ])
    assert_equal [ @entry.id ], recordings.map { |r| r.recordable.schedule_entry_id }.uniq
    assert_equal 2, @entry.timesheets.count
    assert_equal recordings.map(&:recordable_id).sort, @entry.group_timesheets_logged.pluck(:id).sort
  end

  test "ISC-1448 — le repli retrouve les lignes d'avant la colonne par (projet, jour, titre)" do
    former = a_la_main!(@invite).recordable
    other_note = a_la_main!(@tiers, note: "autre chose").recordable

    assert_equal [ former.id ], @entry.group_timesheets_logged.pluck(:id)
    assert_not_includes @entry.group_timesheets_logged.pluck(:id), other_note.id
    assert @entry.group_timesheets_logged?
  end

  test "ISC-1448 — une ligne rattachée à une AUTRE réunion du même jour n'est pas volée" do
    twin = reunion_terminee!("CA de rentrée")
    the_twin = a_la_main!(@invite, entry: twin).recordable

    assert_equal [ the_twin.id ], twin.group_timesheets_logged.pluck(:id)
    assert_empty @entry.group_timesheets_logged
    assert_not @entry.group_timesheets_logged?
  end

  test "ISC-1448 — une ligne à la corbeille ne compte plus, et supprimer la réunion met l'id à NULL" do
    recording = @entry.compose_group_timesheets!(by: @orga, hours: 1, people: [ { user_id: @invite.id } ]).first
    recording.trash!
    assert_empty @entry.group_timesheets_logged

    sheet = recording.recordable
    @entry.recording.destroy!
    assert_nil sheet.reload.schedule_entry_id, "on_delete: :nullify — la ligne survit à sa réunion"
  end

  # ── ISC-1449 — la correction, au modèle ─────────────────────────────────────

  test "ISC-1449 — met à jour, ajoute et met à la corbeille en une transaction, et le dit" do
    @entry.compose_group_timesheets!(by: @orga, hours: 2.5, description: "CA de rentrée",
                                     people: [ { user_id: @orga.id, kilometers: 2 },
                                               { user_id: @invite.id, kilometers: 2 } ])
    guest_row = lignes.find_by(user_id: @invite.id)

    summary = @entry.update_group_timesheets!(by: @orga, hours: 3, description: "CA de rentrée — corrigé",
                                            people: [ { user_id: @orga.id, kilometers: 0 },
                                                      { user_id: @tiers.id, kilometers: 42, billable: false } ])

    assert_equal 1, summary[:updated].size
    assert_equal 1, summary[:created].size
    assert_equal 1, summary[:trashed].size
    assert_equal guest_row.recording, summary[:trashed].first
    assert_equal "trashed", guest_row.recording.reload.status

    corrected = lignes.find_by(user_id: @orga.id)
    assert_equal 3.0, corrected.hours.to_f
    assert_equal 0, corrected.kilometers
    assert_equal "CA de rentrée — corrigé", corrected.description
    assert_equal "#{@orga.display_name} · 3.0 h", corrected.recording.title

    added = lignes.find_by(user_id: @tiers.id)
    assert_equal 42, added.kilometers
    assert_not added.billable?
    assert_equal @entry.id, added.schedule_entry_id
    assert_equal 2, @entry.group_timesheets_logged.count
  end

  test "ISC-1449 — les lignes du repli se rattachent à la première correction" do
    former = a_la_main!(@invite).recordable
    assert_nil former.schedule_entry_id

    @entry.update_group_timesheets!(by: @orga, hours: 2.5, people: [ { user_id: @invite.id, kilometers: 30 } ])
    assert_equal @entry.id, former.reload.schedule_entry_id
    assert_equal 30, former.kilometers
  end

  test "ISC-1449 — tout ou rien : une ligne invalide annule la correction entière" do
    @entry.compose_group_timesheets!(by: @orga, hours: 2.5, people: [ { user_id: @orga.id }, { user_id: @invite.id } ])

    assert_raises(ActiveRecord::RecordInvalid) do
      @entry.update_group_timesheets!(by: @orga, hours: 3,
                                      people: [ { user_id: @orga.id }, { user_id: @invite.id, kilometers: -1 } ])
    end
    assert_equal [ 2.5, 2.5 ], lignes.map { |l| l.hours.to_f }, "rien n'a bougé, pas même la première"
    assert_equal [ "active", "active" ], lignes.map { |l| l.recording.status }
  end

  test "ISC-1449 — les gardes sont celles du pointage : qui, quand, suivi du temps — même par la console" do
    @entry.compose_group_timesheets!(by: @orga, hours: 2.5, people: [ { user_id: @orga.id } ])

    assert_raises(ScheduleEntry::NotOrganizerError) do
      @entry.update_group_timesheets!(by: @invite, hours: 3, people: [ { user_id: @orga.id } ])
    end
    assert_raises(ScheduleEntry::GroupTimesheetError, "personne cochée → refus, pas une corbeille générale") do
      @entry.update_group_timesheets!(by: @orga, hours: 3, people: [])
    end
    @project.update!(time_tracking_enabled: false)
    assert_raises(ScheduleEntry::TimeTrackingDisabledError) do
      @entry.update_group_timesheets!(by: @orga, hours: 3, people: [ { user_id: @orga.id } ])
    end
    @project.update!(time_tracking_enabled: true)
    @entry.update!(meeting_started_at: nil, meeting_ended_at: nil, starts_at: 2.days.from_now, ends_at: 2.days.from_now + 1.hour)
    assert_raises(ScheduleEntry::MeetingStateError) do
      @entry.update_group_timesheets!(by: @orga, hours: 3, people: [ { user_id: @orga.id } ])
    end
    assert_equal 2.5, lignes.sole.hours.to_f, "aucun refus n'a écrit"
  end

  test "ISC-1449 — les personnes proposées incluent celles qui ont déjà une ligne, même désinvitées" do
    @entry.compose_group_timesheets!(by: @orga, hours: 2.5, people: [ { user_id: @tiers.id } ])
    @entry.designate_participants!([ @orga.id, @invite.id ])

    assert_includes @entry.group_timesheet_people.map(&:id), @tiers.id
  end
end
