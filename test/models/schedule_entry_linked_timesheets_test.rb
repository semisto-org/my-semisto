require "test_helper"

# ISC-1457/1458 — CE QU'UN ÉVÉNEMENT PORTE, avant de décider de le supprimer.
#
# Ce qui se prouve ici :
#   • `attached_timesheets` ne retient QUE les lignes qui portent l'id de cet
#     événement, actives, et pas celles d'une autre réunion ni d'un autre projet ;
#   • `presumed_timesheets` ratisse plus large que le repli de
#     `group_timesheets_logged` — même projet, même jour, sans rattachement,
#     QUELLE QUE SOIT la note — et n'attrape jamais une ligne déjà rattachée ;
#   • une ligne à la corbeille sort des deux ensembles ;
#   • le total n'additionne QUE les rattachées.
class ScheduleEntryLinkedTimesheetsTest < ActiveSupport::TestCase
  setup do
    @organizer = users(:one)
    @guest = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer,
                               time_tracking_enabled: true)
    [ @organizer, @guest ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @entry = evenement!("CA de rentrée")
  end

  def evenement!(title, debut: 7.days.ago.change(hour: 9, min: 30))
    Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: debut, ends_at: debut + 150.minutes),
                       title: title).recordable
  end

  def ligne!(person, entry: nil, jour: @entry.group_timesheet_day, note: nil, hours: 2.5, projet: @project)
    Timesheet.compose_for!(project: projet, creator: person,
                           sheet: Timesheet.new(user: person, worked_on: jour, hours: hours,
                                                description: note, schedule_entry: entry))
  end

  # ── Les RATTACHÉES : un fait ────────────────────────────────────────────────

  test "ISC-1457 — seules les lignes portant l'id de cet événement sont rattachées" do
    mine = ligne!(@organizer, entry: @entry).recordable
    ligne!(@guest, entry: evenement!("Autre réunion"))
    ligne!(@guest)

    assert_equal [ mine.id ], @entry.attached_timesheets.map(&:id)
  end

  test "ISC-1457 — une ligne à la corbeille ne compte plus" do
    a = ligne!(@organizer, entry: @entry)
    b = ligne!(@guest, entry: @entry)
    b.trash!

    assert_equal [ a.recordable_id ], @entry.attached_timesheets.map(&:id)
    assert_equal 2.5, @entry.attached_timesheets_hours
  end

  test "ISC-1457 — le total n'additionne que les rattachées" do
    ligne!(@organizer, entry: @entry, hours: 2.5)
    ligne!(@guest, entry: @entry, hours: 1.5)
    ligne!(@guest, hours: 8) # présumée : même jour, rattachée à rien

    assert_equal 4.0, @entry.attached_timesheets_hours
  end

  # ── Les PRÉSUMÉES : une hypothèse, plus large que le repli du pointage ──────

  test "ISC-1458 — même projet, même jour, sans rattachement, quelle que soit la note" do
    without_note = ligne!(@organizer).recordable
    other_note = ligne!(@guest, note: "tout autre chose").recordable

    presumed = @entry.presumed_timesheets.map(&:id)
    assert_includes presumed, without_note.id
    assert_includes presumed, other_note.id
    # Le repli du pointage, lui, exige la note par défaut : la maille d'ici est
    # bien plus large, et c'est la décision.
    assert_not_includes @entry.group_timesheets_logged.pluck(:id), other_note.id
  end

  test "ISC-1458 — une ligne déjà rattachée n'est jamais présumée" do
    attached = ligne!(@organizer, entry: @entry).recordable
    dautre = ligne!(@guest, entry: evenement!("Autre réunion")).recordable

    presumed = @entry.presumed_timesheets.map(&:id)
    assert_not_includes presumed, attached.id
    assert_not_includes presumed, dautre.id
  end

  test "ISC-1458 — un autre jour ou un autre projet reste dehors" do
    eve = ligne!(@organizer, jour: @entry.group_timesheet_day - 1).recordable

    elsewhere = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @organizer,
                               time_tracking_enabled: true)
    elsewhere.project_memberships.find_or_create_by!(user: @organizer)
    outside = ligne!(@organizer, projet: elsewhere).recordable

    presumed = @entry.presumed_timesheets.map(&:id)
    assert_not_includes presumed, eve.id
    assert_not_includes presumed, outside.id
  end
end
