require "test_helper"

# 2026-11-04 — Food Forest Heroes, étape 3 : la quête du Welcome Day. Trois pas
# faisables sur place (se présenter, lever la main, rencontrer l'équipe) donnent
# le badge « Semeur », une seule fois.
class WelcomeQuestTest < ActionDispatch::IntegrationTest
  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @admin = members(:one_member)
    @admin.update!(name: "Michael Brasseur")
    @newcomer = members(:two_member)
    @newcomer.update!(name: "Mohammad Ali", bio: "")
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 1)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })

  test "les trois pas donnent le badge Semeur, le dernier coché par un admin" do
    sign_in_portal(@newcomer)
    get "/my"
    assert_select "[data-testid=welcome-quest]"
    assert_select "[data-testid=quest-step-profile] .line-through", count: 0

    @newcomer.update!(bio: "<p>Jardinière à Namur, curieuse des haies.</p>")
    post "/my/missions/#{@mission.id}/interest", params: { note: "Partante" }
    assert_equal "C'est noté\u00A0! L'équipe du hub te recontacte.", flash[:notice], "deux pas sur trois\u00A0: pas encore de badge"
    assert_nil WelcomeQuest.new(@newcomer).badge

    sign_in_portal(@admin)
    get "/my/missions/welcome", params: { q: "Mohammad" }
    assert_redirected_to "/app/member/missions/welcome?q=Mohammad", "la page v1 mène à l'écran React"
    post "/my/missions/welcome/#{@newcomer.id}/met"
    assert_redirected_to "/app/member/missions/welcome"
    assert_match "gagne le badge Semeur", flash[:notice]
    badge = @newcomer.member_badges.sole
    assert_equal [ "semeur", @admin ], [ badge.key, badge.awarded_by ]

    post "/my/missions/welcome/#{@newcomer.id}/met"
    assert_equal 1, @newcomer.member_badges.count, "un badge se gagne une fois"

    sign_in_portal(@newcomer)
    get "/my"
    assert_select "[data-testid=welcome-quest]", count: 0
    assert_select "[data-testid=welcome-quest-done]"
  end

  test "le badge tombe au dernier pas fait par le membre lui-même" do
    @newcomer.update!(welcome_met_at: Time.current, bio: "<p>Jardinière à Namur.</p>")
    sign_in_portal(@newcomer)
    post "/my/missions/#{@mission.id}/interest", params: { note: "" }
    assert_equal "Bravo, tu gagnes le badge Semeur\u00A0!", flash[:notice]
    assert WelcomeQuest.new(@newcomer).complete?
  end

  test "un membre ne coche pas la rencontre et ne voit pas la liste" do
    sign_in_portal(@newcomer)
    get "/my/missions/welcome"
    assert_response :not_found
    post "/my/missions/welcome/#{@newcomer.id}/met"
    assert_response :not_found
    assert_nil @newcomer.reload.welcome_met_at
  end
end
