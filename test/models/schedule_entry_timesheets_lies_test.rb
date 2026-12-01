require "test_helper"

# ISC-1457/1458 — CE QU'UN ÉVÉNEMENT PORTE, avant de décider de le supprimer.
#
# Ce qui se prouve ici :
#   • `timesheets_rattaches` ne retient QUE les lignes qui portent l'id de cet
#     événement, actives, et pas celles d'une autre réunion ni d'un autre projet ;
#   • `timesheets_presumes` ratisse plus large que le repli de
#     `group_timesheets_logged` — même projet, même jour, sans rattachement,
#     QUELLE QUE SOIT la note — et n'attrape jamais une ligne déjà rattachée ;
#   • une ligne à la corbeille sort des deux ensembles ;
#   • le total n'additionne QUE les rattachées.
class ScheduleEntryTimesheetsLiesTest < ActiveSupport::TestCase
  setup do
    @orga = users(:one)
    @invite = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga,
                               time_tracking_enabled: true)
    [ @orga, @invite ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @entry = evenement!("CA de rentrée")
  end

  def evenement!(titre, debut: 7.days.ago.change(hour: 9, min: 30))
    Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                       recordable: ScheduleEntry.new(starts_at: debut, ends_at: debut + 150.minutes),
                       title: titre).recordable
  end

  def ligne!(personne, entry: nil, jour: @entry.group_timesheet_day, note: nil, hours: 2.5, projet: @project)
    Timesheet.compose_for!(project: projet, creator: personne,
                           sheet: Timesheet.new(user: personne, worked_on: jour, hours: hours,
                                                description: note, schedule_entry: entry))
  end

  # ── Les RATTACHÉES : un fait ────────────────────────────────────────────────

  test "ISC-1457 — seules les lignes portant l'id de cet événement sont rattachées" do
    mienne = ligne!(@orga, entry: @entry).recordable
    ligne!(@invite, entry: evenement!("Autre réunion"))
    ligne!(@invite)

    assert_equal [ mienne.id ], @entry.timesheets_rattaches.map(&:id)
  end

  test "ISC-1457 — une ligne à la corbeille ne compte plus" do
    a = ligne!(@orga, entry: @entry)
    b = ligne!(@invite, entry: @entry)
    b.trash!

    assert_equal [ a.recordable_id ], @entry.timesheets_rattaches.map(&:id)
    assert_equal 2.5, @entry.timesheets_rattaches_hours
  end

  test "ISC-1457 — le total n'additionne que les rattachées" do
    ligne!(@orga, entry: @entry, hours: 2.5)
    ligne!(@invite, entry: @entry, hours: 1.5)
    ligne!(@invite, hours: 8) # présumée : même jour, rattachée à rien

    assert_equal 4.0, @entry.timesheets_rattaches_hours
  end

  # ── Les PRÉSUMÉES : une hypothèse, plus large que le repli du pointage ──────

  test "ISC-1458 — même projet, même jour, sans rattachement, quelle que soit la note" do
    sans_note = ligne!(@orga).recordable
    autre_note = ligne!(@invite, note: "tout autre chose").recordable

    presumes = @entry.timesheets_presumes.map(&:id)
    assert_includes presumes, sans_note.id
    assert_includes presumes, autre_note.id
    # Le repli du pointage, lui, exige la note par défaut : la maille d'ici est
    # bien plus large, et c'est la décision.
    assert_not_includes @entry.group_timesheets_logged.pluck(:id), autre_note.id
  end

  test "ISC-1458 — une ligne déjà rattachée n'est jamais présumée" do
    rattachee = ligne!(@orga, entry: @entry).recordable
    dautre = ligne!(@invite, entry: evenement!("Autre réunion")).recordable

    presumes = @entry.timesheets_presumes.map(&:id)
    assert_not_includes presumes, rattachee.id
    assert_not_includes presumes, dautre.id
  end

  test "ISC-1458 — un autre jour ou un autre projet reste dehors" do
    veille = ligne!(@orga, jour: @entry.group_timesheet_day - 1).recordable

    ailleurs = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @orga,
                               time_tracking_enabled: true)
    ailleurs.project_memberships.find_or_create_by!(user: @orga)
    dehors = ligne!(@orga, projet: ailleurs).recordable

    presumes = @entry.timesheets_presumes.map(&:id)
    assert_not_includes presumes, veille.id
    assert_not_includes presumes, dehors.id
  end
end
