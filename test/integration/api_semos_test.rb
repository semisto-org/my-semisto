require "test_helper"

# API Semos (epic #826, ISC-1600) — les règles du hub, MON portefeuille et son
# relevé, Finances › Semos en totaux. Jamais le solde d'un autre (D13), jamais
# hors du hub du jeton, et rien ne s'écrit par un jeton.
class ApiSemosTest < ActionDispatch::IntegrationTest
  include FinancioTestHelper

  setup do
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @hub = hubs(:wallonie)
    @user = users(:one)
    @member = @user.member
    @policy = @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @auth = auth_for(@user)
  end

  teardown { travel_back }

  def auth_for(user, hub: @hub, scopes: [ "projecto" ])
    token = ApiToken.create!(user: user, hub: hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def json(path, headers: @auth, **params)
    get path, params: params, headers: headers
    JSON.parse(response.body)
  end

  def wallets!
    @wallet = Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    other = members(:two_member).tap { _1.update!(visible_in_directory: true) }
    @other = Semos::Wallet.activate!(other, accepted_version: SemosCharter::VERSION)
    Semos::Transfer.transfer!(from: @member, to: other, amount: "2", memo: "Greffe de pommiers")
  end

  test "les règles du hub : datées, celle en vigueur nommée, une règle à venir annoncée ; rien ne s'écrit" do
    upcoming = @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2027, 1, 1),
                                                                                 demurrage_rate_bp: 200))
    body = json("/api/v1/semos/policies")
    assert_response :success
    assert_equal [ @policy.id, upcoming.id ], body["semos_policies"].map { _1["id"] }
    assert_equal %w[current upcoming], body["semos_policies"].map { _1["status"] }
    assert_equal @policy.id, body["current_id"]
    assert_equal SemosCharter::VERSION, body["charter_version"]
    assert_equal [ 300, -500, 500 ], body["semos_policies"].first.values_at("demurrage_rate_bp", "member_floor_cents", "initial_credit_cents")

    assert_equal 200, json("/api/v1/semos/policies/#{upcoming.id}")["semos_policy"]["demurrage_rate_bp"]
    assert_raises(ActionController::RoutingError) { Rails.application.routes.recognize_path("/api/v1/semos/policies", method: :post) }
  end

  test "les règles d'un autre hub ne se lisent pas" do
    other = Hub.create!(name: "Les 4 Sources", slug: "quatre-sources")
    foreign = other.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    assert_empty json("/api/v1/semos/policies").then { _1["semos_policies"].map { |p| p["id"] } } & [ foreign.id ]
    get "/api/v1/semos/policies/#{foreign.id}", headers: @auth
    assert_response :not_found
  end

  test "mon portefeuille : solde, découvert, ce qui est dépensable, la charte ; puis mon relevé, paginé" do
    body = json("/api/v1/my/semos")
    assert_nil body["semos_wallet"]
    assert body["semos_open"]
    get "/api/v1/my/semos/entries", headers: @auth
    assert_response :not_found
    assert_equal "no_wallet", JSON.parse(response.body).dig("error", "code")

    wallets!
    wallet = json("/api/v1/my/semos")["semos_wallet"]
    assert_equal [ @wallet.id, "active", 300, -500, 800 ],
                 wallet.values_at("id", "status", "balance_cents", "floor_cents", "spendable_cents")
    assert_equal [ SemosCharter::VERSION, false ], wallet["charter"].values_at("accepted_version", "needs_acceptance")
    assert_equal({ "on" => "2026-11-01", "amount_cents" => 9 }, wallet["next_demurrage"])

    entries = json("/api/v1/my/semos/entries")
    assert_equal 2, entries["total"]
    first = entries["semos_entries"].first
    assert_equal [ "transfer", -200, 300 ], first.values_at("kind", "amount_cents", "balance_after_cents")
    assert_equal "à Two · Greffe de pommiers", first["detail"]
    assert_equal [ "initial_grant" ], json("/api/v1/my/semos/entries", limit: 1, offset: 1)["semos_entries"].map { _1["kind"] }
  end

  test "jamais le portefeuille d'un autre, ni celui d'un autre hub" do
    wallets!
    two = auth_for(users(:two))
    assert_equal "à Two · Greffe de pommiers", json("/api/v1/my/semos/entries")["semos_entries"].first["detail"]
    assert_equal @other.id, json("/api/v1/my/semos", headers: two)["semos_wallet"]["id"]
    assert_equal "de One · Greffe de pommiers", json("/api/v1/my/semos/entries", headers: two)["semos_entries"].first["detail"]

    catalunya = auth_for(@user, hub: hubs(:catalunya))
    body = json("/api/v1/my/semos", headers: catalunya)
    assert_nil body["semos_wallet"]
    assert_not body["semos_open"]
  end

  test "Finances › Semos : les totaux du tableau de bord, avec le droit financio seulement" do
    wallets!
    get "/api/v1/financio/semos", headers: auth_for(users(:two), scopes: %w[projecto financio])
    assert_response :forbidden

    financio_grant!(@user, @hub)
    board = json("/api/v1/financio/semos", headers: auth_for(@user, scopes: %w[projecto financio]))["semos"]
    assert board["open"]
    assert_equal [ 1000, 2, true ], board.values_at("circulation_cents", "active_wallets", "chain_ok")
    month = board["months"].first
    assert_equal [ "2026-10", 1000, 200 ], month.values_at("month", "created_cents", "exchanged_cents")
    assert_equal 1000, board["totals"]["created_cents"]
    assert_equal 200, board["totals"]["exchanged_cents"]
    assert_not_includes response.body, "balance_cents", "jamais un solde individuel (D13)"
  end
end
