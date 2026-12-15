require "test_helper"

# v2, la charte des Semos et ses gestes (GET /api/v1/my/semos/charter, POST
# /my/semos/activation, POST /my/semos/charter_acceptance), jumeaux de l'écran
# My Semisto `MySemisto::SemosController`. Ce que ce banc gèle :
# - la charte article par article, la version acceptée, le geste attendu ;
# - activer ouvre le portefeuille avec son crédit, une seule fois ;
# - une version périmée est refusée, sans rien ouvrir ;
# - un geste de l'écran : la case exigée, refusé à un jeton Bearer et en prise
#   d'identité ;
# - réservé aux membres de l'association, et seulement quand les Semos sont ouverts.
# Personnes fictives.
class ApiMySemosCharterTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @hub = hubs(:wallonie)
    @me = person("camille.essai@exemple.org", "Camille Essai", @hub)
  end

  teardown { travel_back }

  def person(email, name, *hubs)
    user = User.create!(email_address: email, password: "password")
    user.member.update!(name: name)
    hubs.each { |hub| Membership.create!(user: user, hub: hub, role: "member") }
    user
  end

  def open_semos!
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
  end

  def body = JSON.parse(response.body)
  def charter = body["my_semos_charter"]

  def gesture(path, headers: ORIGIN, **params)
    post "/api/v1/my/semos/#{path}", headers: headers, as: :json, params: { charter_version: SemosCharter::VERSION, confirm: true }.merge(params)
  end

  test "the charter, article by article, and the gesture it waits for" do
    open_semos!
    sign_in_as @me
    get "/api/v1/my/semos/charter"
    assert_response :success
    expected = SemosCharter.new(SemosPolicy.current_for(@hub))
    assert_equal [ expected.title, SemosCharter::VERSION, "activate", @hub.semos_policies.last.initial_credit_cents ],
                 charter.values_at("title", "version", "gesture", "initial_credit_cents")
    assert_equal expected.articles.map { [ _1.number, _1.title, _1.body ] }, charter["articles"].map { _1.values_at("number", "title", "body") }
    assert_nil charter["accepted"]
  end

  test "activating opens the wallet with its credit, once; the charter then says the version accepted" do
    open_semos!
    sign_in_as @me
    assert_difference -> { SemosAccount.wallets.count } => 1, -> { SemosCharterAcceptance.count } => 1 do
      gesture("activation")
    end
    assert_response :created
    assert_equal I18n.t("my_semisto.semos.activated"), body["message"]
    assert_equal 500, SemosAccount.wallet_of(@me.member).balance_cents
    assert_nil charter["gesture"]
    assert_nil charter["initial_credit_cents"]
    assert_equal SemosCharter::VERSION, charter.dig("accepted", "version")
    assert_equal "Tu as accepté la version #{SemosCharter::VERSION} le 20 octobre 2026.", charter.dig("accepted", "text")

    assert_no_difference -> { SemosAccount.wallets.count } do
      gesture("activation")
    end
    assert_response :unprocessable_content
    assert_equal [ "charter_refused", I18n.t("semos.wallet.errors.already_active").upcase_first ], body["error"].values_at("code", "message")
  end

  test "a stale charter version or an unchecked box is refused, and nothing opens" do
    open_semos!
    sign_in_as @me
    assert_no_difference -> { SemosAccount.wallets.count } do
      gesture("activation", charter_version: SemosCharter::VERSION + 1)
      assert_response :unprocessable_content
      assert_equal [ "charter_refused", I18n.t("semos.wallet.errors.charter_not_accepted").upcase_first ], body["error"].values_at("code", "message")
      gesture("activation", confirm: false)
      assert_response :unprocessable_content
      assert_equal [ "confirm_required", I18n.t("my_semisto.semos.confirm_required") ], body["error"].values_at("code", "message")
    end
  end

  test "a newer version waits for acceptance; accepting records it" do
    open_semos!
    Semos::Wallet.activate!(@me.member, accepted_version: SemosCharter::VERSION)
    SemosCharterAcceptance.where(member_id: @me.member.id).delete_all
    sign_in_as @me
    get "/api/v1/my/semos/charter"
    assert_equal "accept", charter["gesture"]
    assert_nil charter["initial_credit_cents"]
    assert_difference -> { SemosCharterAcceptance.count } => 1 do
      gesture("charter_acceptance")
    end
    assert_response :ok
    assert_equal I18n.t("my_semisto.semos.accepted"), body["message"]
    assert_nil charter["gesture"]
  end

  test "accepting is a gesture of the screen: 403 screen_only for a Bearer token, which still reads the charter" do
    open_semos!
    token = ApiToken.create!(user: @me, hub: @hub, name: "essai", scopes: [ "projecto" ])
    bearer = { "Authorization" => "Bearer #{token.raw_token}" }
    get "/api/v1/my/semos/charter", headers: bearer
    assert_response :success
    assert_no_difference -> { SemosAccount.wallets.count } do
      gesture("activation", headers: bearer)
    end
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
  end

  test "while impersonating, the charter reads but nobody accepts it in the member's name" do
    open_semos!
    admin = person("admin.exemple@exemple.org", "Admin Exemple", @hub)
    admin.update!(superadmin: true)
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @me.id, hub_id: @hub.id }

    get "/api/v1/my/semos/charter"
    assert_response :success
    assert_equal "activate", charter["gesture"]
    assert_no_difference -> { SemosAccount.wallets.count } do
      gesture("activation")
    end
    assert_response :forbidden
    assert_equal [ "impersonation_refused", I18n.t("my_semisto.semos.impersonation_refused") ], body["error"].values_at("code", "message")
  end

  test "Semos not open yet: 404 not_open; members of the association only; 401 without a session" do
    get "/api/v1/my/semos/charter"
    assert_response :unauthorized
    sign_in_as @me
    get "/api/v1/my/semos/charter"
    assert_response :not_found
    assert_equal "not_open", body.dig("error", "code")
    gesture("activation")
    assert_response :not_found

    open_semos!
    # Un compte d'un hub, sans adhésion à l'ASBL.
    product = Hub.create!(name: "Hub d\'essai", slug: "hub-essai").tap(&:ensure_default_structure!)
    outsider = person("ali.produit@exemple.org", "Ali Produit", product)
    outsider.member.member_enrollments.destroy_all
    sign_in_as outsider
    get "/api/v1/my/semos/charter"
    assert_response :forbidden
    assert_equal "asbl_members_only", body.dig("error", "code")
  end

  test "a write from another origin is refused" do
    open_semos!
    sign_in_as @me
    gesture("activation", headers: { "Origin" => "https://ailleurs.exemple.org" })
    assert_response :forbidden
    assert_equal "cross_origin", body.dig("error", "code")
    assert_nil SemosAccount.wallet_of(@me.member)
  end
end
