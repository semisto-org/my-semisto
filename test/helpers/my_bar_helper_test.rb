require "test_helper"

# Redesign 2026-10-24 (PR 5) — la My Bar dit qui tu es et où tu en es.
class MyBarHelperTest < ActionView::TestCase
  include QuandHelper
  include MyBarHelper

  setup do
    @user = users(:two)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Jardin Delvaux", kind: "circle", creator: users(:one),
                              time_tracking_enabled: true)
  end

  test "l'absence déclarée passe avant tout" do
    @user.update!(away_from: Date.current, away_until: Date.current + 9)
    assert_match(/\AAbsent·e jusqu'au /, my_bar_sous_titre(@user, @hub))
  end

  test "sans absence ni rendez-vous, rien sous le prénom" do
    @user.update!(away_from: nil, away_until: nil)
    assert_nil my_bar_sous_titre(@user, @hub)
  end

  # 2026-10-28 (Michael) — la réunion qui approche n'est plus écrite sous le
  # prénom : elle allume la boule de « Agenda », jusqu'à 10 min après le début.
  test "une réunion d'aujourd'hui allume la boule jusqu'à 10 minutes après son début" do
    maintenant = Time.zone.parse("2026-10-28 09:00")
    fenetre = ->(titre, debut) { CurrentEventsQuery::Fenetre.new(recording_id: 1, title: titre, starts_at: debut, opens_at: debut - 20.minutes, closes_at: debut + 1.hour) }
    @fenetres = [ fenetre.("Plus tard", maintenant + 3.hours), fenetre.("Coordination", maintenant - 9.minutes) ]
    assert_equal "Coordination", my_bar_reunion_a_venir(maintenant).title

    @fenetres = [ fenetre.("Coordination", maintenant - 11.minutes) ]
    assert_nil my_bar_reunion_a_venir(maintenant)

    @fenetres = [ fenetre.("Demain", maintenant + 1.day) ]
    assert_nil my_bar_reunion_a_venir(maintenant)
  end

  test "le prochain rendez-vous ne s'écrit plus sous le prénom" do
    @user.update!(away_from: nil, away_until: nil)
    debut = Time.zone.parse("2026-10-28 14:00")
    @fenetres = [ CurrentEventsQuery::Fenetre.new(recording_id: 1, title: "Coordination", starts_at: debut,
                                                  opens_at: debut - 20.minutes, closes_at: debut + 1.hour) ]
    assert_nil my_bar_sous_titre(@user, @hub)
  end

  def current_event_windows = @fenetres || []
end
