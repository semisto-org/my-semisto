require "test_helper"

# 2026-11-04 — Food Forest Heroes, étape 4 : l'horloge du matin. Le 25, un
# rappel aux Heroes sans nouvelles du mois ; à six mois, la question du
# renouvellement ; après six semaines sans heures, le référent prend des
# nouvelles. Un Hero en pause ne reçoit rien.
class MissionLifeServiceTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @hero = members(:two_member)
    @project = Project.create!(hub: @hub, name: "Grainothèque", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 1, duration_kind: "role",
                               project: @project, referent: members(:one_member), status: "filled")
    @assignment = @mission.assignments.create!(member: @hero)
    @assignment.accept!
  end

  teardown { travel_back }

  test "le 25, rappel aux Heroes d'une mission sans nouvelles du mois, pas aux autres" do
    travel_to Date.new(2026, 11, 24)
    assert_equal 0, MissionLife.run!(on: Date.current).reminders
    travel_to Date.new(2026, 11, 25)
    assert_enqueued_email_with MissionMailer, :monthly_reminder, args: ->(args) { args.first == @assignment } do
      assert_equal 1, MissionLife.run!(on: Date.current).reminders
    end
    @mission.updates.create!(author: @hero, body: "<p>Tout va bien</p>")
    assert_equal 0, MissionLife.run!(on: Date.current).reminders
  end

  test "un Hero en pause ne reçoit pas le rappel" do
    travel_to Date.new(2026, 11, 25)
    @assignment.pause!(Date.current + 10)
    assert_equal 0, MissionLife.run!(on: Date.current).reminders
  end

  test "six mois : la question une seule fois" do
    @assignment.update!(engagement_accepted_at: 6.months.ago - 1.day)
    assert_equal 1, MissionLife.run!(on: Date.current).renewals
    assert_equal 0, MissionLife.run!(on: Date.current).renewals
  end

  test "six semaines sans heures : le référent prend des nouvelles, une fois" do
    @assignment.update!(started_on: 2.months.ago.to_date)
    assert_enqueued_email_with MissionMailer, :inactivity, args: ->(args) { args.first == @assignment } do
      assert_equal 1, MissionLife.run!(on: Date.current).inactivity
    end
    assert_equal 0, MissionLife.run!(on: Date.current).inactivity, "pas deux fois de suite"
  end

  test "des heures récentes : pas de relance" do
    @assignment.update!(started_on: 2.months.ago.to_date)
    Recording.compose!(bucket: @project, creator: users(:two), parent: nil,
                       recordable: Timesheet.new(user: users(:two), hours: 2, billable: false, worked_on: Date.current - 10),
                       title: "temps")
    assert_equal 0, MissionLife.run!(on: Date.current).inactivity
  end
end
