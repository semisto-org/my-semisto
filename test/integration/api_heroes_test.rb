require "test_helper"

# 2026-11-04 — Food Forest Heroes, étape 10 (ISC-1611) : l'API complète. Les
# gestes de l'écran par jeton, avec les mêmes gardes.
class ApiHeroesTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    @admin = members(:one_member)
    @member = members(:two_member)
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 2, category: "nursery_school")
  end

  def request_headers(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "cli-#{SecureRandom.hex(3)}")
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def json = JSON.parse(response.body)

  test "un admin publie et complète une mission, résultats et indicateurs compris" do
    post "/api/v1/missions", headers: request_headers(users(:one)), as: :json,
         params: { title: "Animer les mercredis", description_html: "<p>Avec les enfants du quartier.</p>", category: "kids",
                   places: 3, outcomes: [ { title: "Dix mercredis animés" } ], indicators: [ { name: "Enfants accueillis", target: 40 } ] }
    assert_response :created
    mission = Mission.find(json["mission"]["id"])
    assert_equal [ "open", "Avec les enfants du quartier." ], [ mission.status, mission.description.to_plain_text ]
    keep = mission.outcomes.sole

    patch "/api/v1/missions/#{mission.id}", headers: request_headers(users(:one)), as: :json,
          params: { places: 4, outcomes: [ { id: keep.id, title: keep.title }, { title: "Une fête de fin" } ] }
    assert_response :success
    assert_equal [ 4, [ "Dix mercredis animés", "Une fête de fin" ] ], [ mission.reload.places, mission.outcomes.map(&:title) ]
    assert_equal 1, mission.indicators.count, "une liste absente ne bouge pas"

    patch "/api/v1/missions/#{mission.id}", headers: request_headers(users(:two)), as: :json, params: { places: 9 }
    assert_response :forbidden
  end

  test "un membre propose une idée, d'autres la soutiennent, l'admin la valide" do
    post "/api/v1/missions", headers: request_headers(users(:two)), as: :json,
         params: { title: "Un atelier greffe", category: "nursery_school", status: "open", places: 9 }
    assert_response :created
    idea = Mission.find(json["mission"]["id"])
    assert_equal [ "proposed", 1, @member ], [ idea.status, idea.places, idea.created_by ]

    post "/api/v1/missions/#{idea.id}/vote", headers: request_headers(users(:one))
    assert_equal 1, json["mission"]["votes_count"]
    post "/api/v1/missions/#{idea.id}/accept", headers: request_headers(users(:two))
    assert_response :forbidden
    post "/api/v1/missions/#{idea.id}/accept", headers: request_headers(users(:one)), params: { note: "Bonne idée" }
    assert_equal "open", idea.reload.status
  end

  test "lever la main, donner des nouvelles, dire merci" do
    post "/api/v1/missions/#{@mission.id}/interest", headers: request_headers(users(:two)), params: { note: "Libre le samedi" }
    assert_response :success
    assert_equal "Libre le samedi", @mission.interests.sole.note

    post "/api/v1/missions/#{@mission.id}/updates", headers: request_headers(users(:two)), params: { body_html: "<p>Coucou</p>" }
    assert_response :forbidden, "pas encore Hero"
    assignment = @mission.assignments.create!(member: @member, assigned_by: @admin)
    assignment.accept!
    post "/api/v1/missions/#{@mission.id}/updates", headers: request_headers(users(:two)), params: { body_html: "<p>Vingt sachets triés.</p>" }
    assert_response :created

    post "/api/v1/missions/#{@mission.id}/thanks", headers: request_headers(users(:one)), params: { to_member_id: @member.id, note: "Bravo" }
    assert_response :created
    get "/api/v1/missions/#{@mission.id}", headers: request_headers(users(:two))
    assert_equal [ @member.id ], json["mission"]["team"].map { _1.dig("member", "id") }
    assert_match "Vingt sachets", json["mission"]["updates"].first["body_text"]
    assert_equal 1, json["mission"]["thanks_count"]

    delete "/api/v1/missions/#{@mission.id}/interest", headers: request_headers(users(:two))
    assert_response :no_content
  end

  test "mon parcours et mon positionnement" do
    patch "/api/v1/my/heroes/positioning", headers: request_headers(users(:two)), as: :json,
          params: { path: "discovering", chantiers: %w[kids nursery_school], hero_alerts: true }
    assert_response :success
    assert_equal [ "discovering", %w[kids nursery_school], true ],
                 json["heroes"]["positioning"].values_at("path", "chantiers", "hero_alerts")
    patch "/api/v1/my/heroes/positioning", headers: request_headers(users(:two)), as: :json, params: { time: "unknown" }
    assert_equal [ "discovering", "unknown" ], json["heroes"]["positioning"].values_at("path", "time"), "par clé présente"
    patch "/api/v1/my/heroes/positioning", headers: request_headers(users(:two)), as: :json, params: { chantiers: %w[kids nursery_school communication conferences] }
    assert_response :unprocessable_entity

    get "/api/v1/my/heroes", headers: request_headers(users(:two))
    assert_response :success
    assert json["heroes"].key?("badges")
  end
end
