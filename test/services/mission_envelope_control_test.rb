require "test_helper"

# 2026-11-04 — Food Forest Heroes : l'enveloppe d'heures d'une mission. Les
# heures au-delà du temps prévu (le mois pour un rôle, le total pour une
# mission ponctuelle) attendent le ok du référent ; avant, elles passent.
class MissionEnvelopeControlTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.local(2026, 10, 16, 2, 50)
    @hub = hubs(:wallonie)
    @hub.ensure_default_structure!
    @user = users(:two)
    @member = members(:two_member)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    @project = Project.create!(hub: @hub, name: "Grainothèque", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 1, duration_kind: "role",
                               hours_envelope: 4, project: @project, referent: members(:one_member))
    hero!(@member)
  end

  teardown { travel_back }

  # Seules les heures des Heroes comptent pour la mission.
  def hero!(member, since: Date.new(2026, 9, 1))
    @mission.assignments.find_or_create_by!(member: member) do |a|
      a.assign_attributes(status: "active", engagement_accepted_at: since, started_on: since)
    end
  end

  def sheet(hours:, worked_on:, user: @user)
    Recording.compose!(bucket: @project, creator: user, parent: nil,
                       recordable: Timesheet.new(user: user, hours: hours, billable: false, worked_on: worked_on),
                       title: "temps").recordable
  end

  test "dans le temps prévu tout est crédité ; au-delà, la ligne attend le ok du référent, prévenu par email" do
    sheet(hours: 3, worked_on: Date.new(2026, 10, 2))
    over = sheet(hours: 2, worked_on: Date.new(2026, 10, 9))
    result = nil
    # La personne (sa ligne attend) et le référent (dire ok), pas les Finances.
    assert_enqueued_emails 2 do
      result = Semos::Control.run!(on: Date.current)
    end
    assert_equal 1, result.flagged
    flag = SemosFlag.sole
    assert_equal [ "mission_envelope", over.id ], [ flag.kind, flag.timesheet_id ]
    assert_match "Tenir la grainothèque", flag.reason
    assert_match "en octobre 2026", flag.reason

    emission = Semos::Emission.run!(on: Date.current)
    assert_equal 1, emission.granted
    assert_equal 300, @mission.contributions.total_semos_cents

    flag.clear!(by: users(:one))
    Semos::Control.run!(on: Date.current)
    Semos::Emission.run!(on: Date.current)
    assert_equal 500, @mission.contributions.total_semos_cents
  end

  test "un rôle repart à zéro chaque mois" do
    sheet(hours: 4, worked_on: Date.new(2026, 9, 30)) # avant l'ouverture : compte pour septembre
    sheet(hours: 4, worked_on: Date.new(2026, 10, 3))
    assert_equal 0, Semos::Control.run!(on: Date.current).flagged
  end

  # Une journée de plantation dans un projet au long cours (2026-12-24).
  def one_day_mission!(day)
    @mission.update!(duration_kind: "one_off", starts_on: day, ends_on: day)
  end

  test "une mission d'un jour ne compte que les heures de ses Heroes ce jour-là, pas celles du projet" do
    day = Date.new(2026, 10, 9)
    one_day_mission!(day)
    Semos::Wallet.activate!(members(:one_member), accepted_version: SemosCharter::VERSION)
    sheet(hours: 8, worked_on: Date.new(2026, 10, 2))                   # le Hero, un autre jour du projet
    mine = sheet(hours: 4, worked_on: day)
    sheet(hours: 9, worked_on: day, user: users(:one))                  # l'équipe du projet, le même jour
    sheet(hours: 7, worked_on: Date.new(2026, 10, 12), user: users(:one))

    assert_equal [ mine ], @mission.contributions.sheets
    assert_no_enqueued_emails { assert_equal 0, Semos::Control.run!(on: Date.current).flagged }
    assert_equal 4, Semos::Emission.run!(on: Date.current).granted
  end

  test "la journée de mission dépassée par un Hero attend toujours un ok" do
    one_day_mission!(Date.new(2026, 10, 9))
    over = sheet(hours: 5, worked_on: Date.new(2026, 10, 9))
    assert_equal 1, Semos::Control.run!(on: Date.current).flagged
    assert_equal over.id, SemosFlag.sole.timesheet_id
  end

  test "un rôle compte du jour de l'engagement à celui du départ, mission terminée comprise" do
    assignment = hero!(@member)
    assignment.update!(started_on: Date.new(2026, 10, 5))
    sheet(hours: 1, worked_on: Date.new(2026, 10, 4))
    kept = [ sheet(hours: 1, worked_on: Date.new(2026, 10, 5)), sheet(hours: 1, worked_on: Date.new(2026, 10, 12)) ]
    sheet(hours: 1, worked_on: Date.new(2026, 10, 13))
    # 23 h 30 UTC le 11 = le 12 octobre à Bruxelles.
    assignment.update!(status: "ended", end_kind: "completed", ended_at: Time.utc(2026, 10, 11, 23, 30))
    assert_equal kept, @mission.contributions.sheets
  end

  test "un appel sans engagement accepté ne compte pas, et une ligne ne compte qu'une fois" do
    line = sheet(hours: 2, worked_on: Date.new(2026, 10, 9))
    other = Mission.create!(hub: @hub, title: "Autre mission", places: 1, duration_kind: "role", project: @project)
    pending = other.assignments.create!(member: @member)
    assert_empty other.contributions.sheets
    pending.update!(status: "active", engagement_accepted_at: Time.current, started_on: Date.new(2026, 10, 1))
    assert_equal [ line ], MissionContributions.sheets_of(Mission.where(project: @project)).to_a
  end

  test "la migration lève les signalements des heures hors mission et garde les vrais dépassements" do
    require Rails.root.join("db/migrate/20261224100000_lift_envelope_flags_outside_missions")
    day = Date.new(2026, 10, 9)
    one_day_mission!(day)
    outside = sheet(hours: 7, worked_on: Date.new(2026, 10, 12))
    within = sheet(hours: 4, worked_on: day)
    over = sheet(hours: 2, worked_on: day)
    flags = [ outside, within, over ].map do |line|
      SemosFlag.create!(hub: @hub, timesheet: line, user: @user, kind: "mission_envelope", worked_on: line.worked_on, hours: line.hours,
                        data: { mission: @mission.title, envelope: "4", period: "", mission_id: @mission.id, limit: "4.0", excess: "2.0" })
    end
    LiftEnvelopeFlagsOutsideMissions.new.up
    assert_equal %w[lifted lifted pending], flags.map { _1.reload.status }

    # La nuit suivante crédite ce qui est levé et ne le retient pas à nouveau.
    assert_equal 0, Semos::Control.run!(on: Date.current).flagged
    assert_equal 2, Semos::Emission.run!(on: Date.current).granted
  end

  test "une mission accomplie compte les heures de qui a été appelé sans avoir cliqué son engagement" do
    day = Date.new(2026, 10, 9)
    one_day_mission!(day)
    @mission.assignments.destroy_all
    @mission.assignments.create!(member: @member)
    @mission.reload
    line = sheet(hours: 4, worked_on: day)
    assert_empty @mission.contributions.sheets
    @mission.complete!(by: members(:one_member))
    assert_equal [ line ], @mission.contributions.sheets
  end

  test "la migration lève aussi les signalements anciens, sans mission_id" do
    require Rails.root.join("db/migrate/20261224110000_lift_legacy_envelope_flags_outside_missions")
    day = Date.new(2026, 10, 9)
    one_day_mission!(day)
    Mission.create!(hub: @hub, title: "Autre mission", places: 1, duration_kind: "role", project: @project)
    outside = sheet(hours: 7, worked_on: Date.new(2026, 10, 12))
    within = sheet(hours: 4, worked_on: day)
    over = sheet(hours: 2, worked_on: day)
    flags = [ outside, within, over ].map do |line|
      SemosFlag.create!(hub: @hub, timesheet: line, user: @user, kind: "mission_envelope", worked_on: line.worked_on, hours: line.hours,
                        data: { mission: @mission.title, envelope: "4", period: "" })
    end
    LiftLegacyEnvelopeFlagsOutsideMissions.new.up
    assert_equal %w[lifted lifted pending], flags.map { _1.reload.status }
  end
end
