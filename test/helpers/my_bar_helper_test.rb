require "test_helper"

# Redesign 2026-10-24 (PR 5) — la My Bar dit qui tu es et où tu en es.
class MyBarHelperTest < ActionView::TestCase
  include WhenHelper
  include MyBarHelper

  setup do
    @user = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Jardin Delvaux", kind: "circle", creator: users(:one),
                              time_tracking_enabled: true)
  end

  test "l'absence déclarée passe avant tout" do
    @user.update!(away_from: Date.current, away_until: Date.current + 9)
    assert_match(/\AAbsent·e jusqu'au /, my_bar_subtitle(@user, @hub))
  end

  test "sans absence ni rendez-vous, rien sous le prénom" do
    @user.update!(away_from: nil, away_until: nil)
    assert_nil my_bar_subtitle(@user, @hub)
  end

  # 2026-10-28 (Michael) — la réunion qui approche n'est plus écrite sous le
  # prénom : elle allume la boule de « Agenda », jusqu'à 10 min après le début.
  test "une réunion d'aujourd'hui allume la boule jusqu'à 10 minutes après son début" do
    now = Time.zone.parse("2026-10-28 09:00")
    pane = ->(title, start) { CurrentEventsQuery::Window.new(recording_id: 1, title: title, starts_at: start, opens_at: start - 20.minutes, closes_at: start + 1.hour) }
    @time_windows = [ pane.("Plus tard", now + 3.hours), pane.("Coordination", now - 9.minutes) ]
    assert_equal "Coordination", my_bar_upcoming_meeting(now).title

    @time_windows = [ pane.("Coordination", now - 11.minutes) ]
    assert_nil my_bar_upcoming_meeting(now)

    @time_windows = [ pane.("Demain", now + 1.day) ]
    assert_nil my_bar_upcoming_meeting(now)
  end

  test "le prochain rendez-vous ne s'écrit plus sous le prénom" do
    @user.update!(away_from: nil, away_until: nil)
    start = Time.zone.parse("2026-10-28 14:00")
    @time_windows = [ CurrentEventsQuery::Window.new(recording_id: 1, title: "Coordination", starts_at: start,
                                                  opens_at: start - 20.minutes, closes_at: start + 1.hour) ]
    assert_nil my_bar_subtitle(@user, @hub)
  end

  def current_event_windows = @time_windows || []
end
