require "test_helper"

# 2026-11-04 — Food Forest Heroes, étape 6 : le parcours. Le niveau suit la
# présence et les missions vécues (jamais les heures), les badges se posent une
# fois, le compteur des mois où l'on a semé ne redescend jamais.
class HeroJourneyTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @member = members(:two_member)
  end

  teardown do
    MySemisto::AuthThrottle.reset!
    travel_back
  end

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  def live_mission!(title, accepted_at:, ended: nil)
    mission = Mission.create!(hub: @hub, title: title, places: 1)
    a = mission.assignments.create!(member: @member)
    a.update!(status: "active", engagement_accepted_at: accepted_at, started_on: accepted_at.to_date)
    a.end!(kind: ended, handover_note: "Le carnet est sur l'étagère") if ended
    a
  end

  test "les niveaux suivent la présence et les missions, pas les heures" do
    # Les mois de présence se comptent au calendrier : selon le jour du mois où
    # le banc tourne, « six mois plus tard » en comptait cinq ou six (rouge le
    # 29 novembre). On part d'un milieu de mois fixe.
    travel_to Time.zone.local(2026, 11, 4, 10, 0)
    journey = -> { HeroJourney.new(@member.reload) }
    assert_nil journey.call.level
    live_mission!("Grainothèque", accepted_at: 1.month.ago)
    assert_equal "graine", journey.call.level.key
    travel 3.months
    assert_equal "pousse", journey.call.level.key
    travel 3.months
    assert_equal "pousse", journey.call.level.key, "six mois mais une seule mission"
    live_mission!("Instagram", accepted_at: 1.day.ago)
    assert_equal "jeune_arbre", journey.call.level.key
    assert_equal({ months: 5, missions: 2 }, journey.call.missing_for_next)
  end

  test "les badges mérités se posent une fois, la page les montre" do
    live_mission!("Grainothèque", accepted_at: 2.months.ago, ended: "handover")
    sign_in_portal(@member)
    get "/my/missions/journey"
    assert_response :success
    assert_equal %w[premier_pas relais], @member.member_badges.pluck(:key).sort
    assert_select "[data-testid=journey-badge][data-earned=true]", count: 2
    assert_select "[data-testid=journey-level-name]", text: "Graine"
    get "/my/missions/journey"
    assert_equal 2, @member.member_badges.count
  end

  test "le compteur compte les mois où l'on a semé" do
    a = live_mission!("Grainothèque", accepted_at: 3.months.ago)
    a.mission.updates.create!(author: @member, body: "<p>Octobre</p>", month: Date.new(2026, 10, 1))
    a.mission.updates.create!(author: @member, body: "<p>Encore octobre</p>", month: Date.new(2026, 10, 1))
    a.mission.updates.create!(author: @member, body: "<p>Septembre</p>", month: Date.new(2026, 9, 1))
    journey = HeroJourney.new(@member)
    assert_equal 2, journey.sown_months
    assert_includes journey.earned_keys, "conteur"
  end

  test "une idée validée donne le badge Semeur d'idées, chaque matin" do
    Mission.create!(hub: @hub, title: "Atelier greffe", places: 1, status: "open", created_by: @member, proposed_at: 1.week.ago)
    assert_equal 1, MissionLife.run!(on: Date.current).badges
    assert_equal [ "idees" ], @member.member_badges.pluck(:key)
  end
end
