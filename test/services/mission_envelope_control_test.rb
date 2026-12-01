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
  end

  teardown { travel_back }

  def sheet(hours:, worked_on:)
    Recording.compose!(bucket: @project, creator: @user, parent: nil,
                       recordable: Timesheet.new(user: @user, hours: hours, billable: false, worked_on: worked_on),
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
end
