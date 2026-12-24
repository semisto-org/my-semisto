require "test_helper"

# 2026-11-04 — Food Forest Heroes, étape 8 : ensemble. Les mercis, le Hero du
# mois voté par les membres, le parrainage, « Ma semaine », le fil et le défi,
# l'e-mail du lundi.
class HeroesTogetherTest < ActionDispatch::IntegrationTest
  include PortailSurHoteDedie

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @admin = members(:one_member)
    @admin.update!(name: "Michael Brasseur")
    @hero = members(:two_member)
    @hero.update!(name: "Mohammad Ali")
    @project = Project.create!(hub: @hub, name: "Grainothèque", kind: "circle", creator: users(:one), time_tracking_enabled: true)
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2, project: @project, status: "open")
    @assignment = @mission.assignments.create!(member: @hero)
    @assignment.accept!
    @assignment.update!(started_on: 3.months.ago.to_date)
  end

  teardown do
    MySemisto::AuthThrottle.reset!
    travel_back
  end

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  def sheet!(hours, on)
    Recording.compose!(bucket: @project, creator: users(:two), parent: nil,
                       recordable: Timesheet.new(user: users(:two), hours: hours, billable: false, worked_on: on), title: "temps")
  end

  test "un membre dit merci à un Hero ; le merci apparaît sur la mission, dans le fil et dans le parcours" do
    sign_in_portal(@admin)
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-thank]"
    post "/my/missions/#{@mission.id}/thanks", params: { to_member_id: @hero.id, note: "Bravo pour l'inventaire" }
    thanks = MissionThank.sole
    assert_equal [ @admin, @hero, "Bravo pour l'inventaire" ], [ thanks.from_member, thanks.to_member, thanks.note ]
    get "/my/missions"
    assert_select "[data-testid=feed-item]", text: /Michael remercie Mohammad/

    sign_in_portal(@hero)
    get "/my/missions/#{@mission.id}"
    assert_select "[data-testid=mission-thank]", { count: 0 }, "on ne se remercie pas soi-même"
    get "/my/missions/journey"
    assert_select "[data-testid=journey-thanks]", text: /Bravo pour l'inventaire/
  end

  test "le Hero du mois : on vote du 1er au 7 pour quelqu'un qui a semé, pas pour soi ; le résultat dès le 8" do
    travel_to Date.new(2026, 12, 3)
    sheet!(2, Date.new(2026, 11, 10))
    sign_in_portal(@admin)
    get "/my/missions/hero-du-mois", params: { hub_id: @hub.id }
    assert_select "[data-testid=hero-month-candidate]", text: /Mohammad Ali/
    post "/my/missions/hero-du-mois", params: { hub_id: @hub.id, candidate_id: @hero.id }
    assert_equal @hero, HeroMonthVote.sole.candidate

    sign_in_portal(@hero)
    post "/my/missions/hero-du-mois", params: { hub_id: @hub.id, candidate_id: @hero.id }
    assert_equal 1, HeroMonthVote.count, "pas pour soi"

    travel_to Date.new(2026, 12, 8)
    get "/my/missions"
    assert_select "[data-testid=hero-month-winner]", text: "Mohammad Ali"
    post "/my/missions/hero-du-mois", params: { hub_id: @hub.id, candidate_id: @hero.id }
    assert_match "1er au 7", flash[:alert]
  end

  test "le défi du mois compte les heures données ensemble" do
    travel_to Date.new(2026, 11, 20)
    sheet!(20, Date.new(2026, 10, 5))
    sheet!(3, Date.new(2026, 11, 5))
    week = HeroesWeek.new([ @hub.id ])
    assert_equal [ 3.0, 22 ], [ week.hours_this_month, week.target ]
  end

  test "un admin donne un parrain ; « Ma semaine » reste privée et l'e-mail du lundi se coupe" do
    other = Mission.create!(hub: @hub, title: "Instagram", places: 1, status: "open")
    mentor_assignment = other.assignments.create!(member: @admin)
    mentor_assignment.accept!
    sign_in_portal(@admin)
    post "/my/missions/#{@mission.id}/assignments/#{@assignment.id}/mentor", params: { mentor_id: @admin.id }
    assert_equal @admin, @assignment.reload.mentor

    sign_in_portal(@hero)
    patch "/my/missions/week", params: { week_intention: "Trier les courges", heroes_weekly_email: "0" }
    @hero.reload
    assert_equal [ "Trier les courges", false ], [ @hero.week_intention, @hero.heroes_weekly_email ]
    get "/my/missions/journey"
    assert_select "[data-testid=journey-week-intention]", text: "Trier les courges"
  end

  test "l'e-mail du lundi part aux Heroes quand la semaine a vécu" do
    travel 8.days
    assert_no_enqueued_emails { HeroesWeeklyJob.perform_now }
    @mission.updates.create!(author: @hero, body: "<p>Vingt sachets</p>")
    assert_enqueued_email_with MissionMailer, :weekly, args: ->(args) { args.first == @hero } do
      HeroesWeeklyJob.perform_now
    end
    mail = MissionMailer.weekly(@hero)
    assert_match "Mohammad donne des nouvelles de Tenir la grainothèque", mail.text_part.body.to_s
    @hero.update!(heroes_weekly_email: false)
    assert_equal 0, HeroesWeeklyJob.perform_now
  end
end
