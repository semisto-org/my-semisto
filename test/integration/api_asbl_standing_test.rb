require "test_helper"

# 2026-10-18 — « en ordre de cotisation ? » pour Semisto Terranova (remise membre
# sur le plan Home). Une question, deux champs, un scope dédié, et une réponse qui
# ne dit jamais si la personne existe.
class ApiAsblStandingTest < ActionDispatch::IntegrationTest
  PATH = "/api/v1/asbl/standing".freeze

  setup do
    @admin = users(:one)
    @hub = hubs(:wallonie)
    assert Membership.find_by(user: @admin, hub: @hub).admin?, "prémisse : users(:one) est admin de Wallonie"
    @token = ApiToken.create!(user: @admin, hub: @hub, name: "Semisto Terranova", scopes: [ ApiToken::ASBL_STANDING ])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @structure = Structure.find_or_create_by!(hub: @hub, name: "Semisto ASBL") { |s| s.default = true }
  end

  def enroll(email, fees)
    member = Member.create!(name: "Membre #{email}", email: email)
    enrollment = MemberEnrollment.create!(hub: @hub, member: member, status: "active", membership_type: "adherent",
                                          joined_on: Date.new(2025, 1, 1), structure: @structure)
    fees.each do |starts_on, ends_on, status|
      MembershipFee.create!(hub: @hub, member_enrollment: enrollment, structure: @structure,
                            starts_on: starts_on, ends_on: ends_on, amount_cents: 4200,
                            status: status, source: "paid_manual")
    end
    member
  end

  def standing(email, headers: @auth)
    post PATH, params: { email: email }.to_json, headers: headers.merge("Content-Type" => "application/json")
    JSON.parse(response.body)
  end

  test "un membre en ordre : true et la date jusqu'où il est couvert, rien d'autre" do
    finish = Date.current.end_of_year
    enroll("ana@exemple.org", [ [ finish.beginning_of_year, finish, "paid" ] ])

    body = standing("ana@exemple.org")
    assert_response :success
    assert_equal({ "in_good_standing" => true, "paid_through" => finish.iso8601 }, body)
  end

  test "un membre échu répond comme une adresse inconnue" do
    past = Date.current.prev_year
    enroll("bert@exemple.org", [ [ past.beginning_of_year, past.end_of_year, "paid" ],
                                 [ Date.current.beginning_of_year, Date.current.end_of_year, "pending" ] ])

    assert_equal({ "in_good_standing" => false, "paid_through" => nil }, standing("bert@exemple.org"))
    assert_response :success
  end

  test "une adresse inconnue : false, null, en 200" do
    assert_equal({ "in_good_standing" => false, "paid_through" => nil }, standing("personne@nulle-part.exemple.org"))
    assert_response :success
  end

  test "la casse et les espaces ne comptent pas" do
    enroll("clara@exemple.org", [ [ Date.current.beginning_of_year, Date.current.end_of_year, "paid" ] ])
    assert_equal true, standing("  Clara@Exemple.ORG ")["in_good_standing"]
  end

  test "l'adresse du compte utilisateur et celle de la fiche contact du hub comptent aussi" do
    member = enroll("dora@exemple.org", [ [ Date.current.beginning_of_year, Date.current.end_of_year, "paid" ] ])
    User.create!(email_address: "dora.login@exemple.org", password: SecureRandom.hex(12), member: member)
    @hub.contacts.create!(kind: "person", first_name: "Dora", last_name: "Contact",
                          email: "Dora.Crm@Exemple.org", member: member)

    assert_equal true, standing("DORA.LOGIN@exemple.org")["in_good_standing"]
    assert_equal true, standing("dora.crm@exemple.org")["in_good_standing"]
  end

  test "isolation : une adhésion d'un autre hub ne compte pas" do
    other = hubs(:catalunya)
    structure = Structure.find_or_create_by!(hub: other, name: "Semisto Catalunya") { |s| s.default = true }
    member = Member.create!(name: "Eli", email: "eli@exemple.org")
    enrollment = MemberEnrollment.create!(hub: other, member: member, status: "active", membership_type: "adherent",
                                          joined_on: Date.new(2025, 1, 1), structure: structure)
    MembershipFee.create!(hub: other, member_enrollment: enrollment, structure: structure,
                          starts_on: Date.current.beginning_of_year, ends_on: Date.current.end_of_year,
                          amount_cents: 4200, status: "paid", source: "paid_manual")

    assert_equal false, standing("eli@exemple.org")["in_good_standing"]
  end

  test "sans le scope dédié : 403 insufficient_scope, même pour un admin" do
    token = ApiToken.create!(user: @admin, hub: @hub, name: "cli", scopes: %w[projecto])
    body = standing("ana@exemple.org", headers: { "Authorization" => "Bearer #{token.raw_token}" })
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
    assert_equal "asbl:standing", body.dig("error", "required")
  end

  test "le scope porté par un non-admin est inerte (403)" do
    member = users(:two)
    assert_not Membership.find_by(user: member, hub: @hub).admin?, "prémisse : users(:two) n'est pas admin"
    token = ApiToken.create!(user: member, hub: @hub, name: "escalade", scopes: [ ApiToken::ASBL_STANDING ])
    standing("ana@exemple.org", headers: { "Authorization" => "Bearer #{token.raw_token}" })
    assert_response :forbidden
  end

  test "sans jeton : 401" do
    standing("ana@exemple.org", headers: {})
    assert_response :unauthorized
  end

  # La garde `confine_service_token!` : même les routes qui ne demandent aucun
  # scope (l'API ASBL, gardée par le seul rôle admin) refusent ce jeton.
  test "le jeton dédié ne peut rien d'autre, même émis par un admin" do
    get "/api/v1/recordings", headers: @auth
    assert_response :forbidden
    get "/api/v1/asbl/fees", headers: @auth
    assert_response :forbidden
    assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
    get "/api/v1/me", headers: @auth
    assert_response :forbidden
  end

  test "sans email : 400 param_missing" do
    post PATH, params: {}.to_json, headers: @auth.merge("Content-Type" => "application/json")
    assert_response :bad_request
  end

  test "l'adresse est filtrée des journaux" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal "[FILTERED]", filter.filter("email" => "ana@exemple.org")["email"]
  end

  test "le scope n'est jamais émis en lot (OAuth/MCP) et l'OpenAPI servi documente la route" do
    assert_includes ApiToken::SCOPES, ApiToken::ASBL_STANDING
    assert_not_includes Oauth::TokensController::TOKEN_SCOPES, ApiToken::ASBL_STANDING
    assert_not_includes NovaApi::SCOPES, ApiToken::ASBL_STANDING

    get "/api/v1/openapi.json"
    spec = JSON.parse(response.body)
    op = spec.dig("paths", "/asbl/standing", "post")
    assert op, "POST /asbl/standing absent de l'OpenAPI servi"
    assert_match "asbl:standing", op["summary"]
    assert_equal %w[in_good_standing paid_through],
                 op.dig("responses", "200", "content", "application/json", "schema", "properties").keys
  end
end
