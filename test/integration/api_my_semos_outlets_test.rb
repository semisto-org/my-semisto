require "test_helper"

# v2, un débouché des pôles et l'achat (GET /api/v1/my/semos/outlets/:id, POST
# …/purchases), jumeaux de l'écran My Semisto `MySemisto::SemosOutletsController`.
# Ce que ce banc gèle :
# - la page : ce que la v1 montre (prix, plafond, stock, solde, état du cadre
#   d'achat, bons du membre pour ce débouché), seulement dans les hubs du membre ;
# - l'achat : la case exigée, le bon émis, le solde et le stock qui baissent ;
# - les refus de `Semos::Purchase` (plancher, stock, quantité), sans rien écrire ;
# - un achat ne part qu'une fois (Idempotency-Key) ;
# - un geste de l'écran : refusé à un jeton Bearer et en prise d'identité.
# Personnes et montants fictifs.
class ApiMySemosOutletsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @hub = hubs(:wallonie)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    @academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 1)
    @plant = @hub.semos_outlets.create!(pole: @nursery, title: "Godet", price_cents: 100, member_yearly_cap: 30, pole_wide_cap: true,
                                        description: "Un plant de la pépinière-école.")
    @day = @hub.semos_outlets.create!(pole: @academy, title: "Journée de module", price_cents: 300, stock: 3)
    @me = person("camille.essai@exemple.org", "Camille Essai", @hub)
  end

  teardown { travel_back }

  def person(email, name, *hubs)
    user = User.create!(email_address: email, password: "password")
    user.member.update!(name: name)
    hubs.each { |hub| Membership.create!(user: user, hub: hub, role: "member") }
    user
  end

  def activate!(user = @me) = Semos::Wallet.activate!(user.member, accepted_version: SemosCharter::VERSION)
  def body = JSON.parse(response.body)
  def page = body["my_semos_outlet"]

  def buy(outlet, headers: ORIGIN, key: SecureRandom.uuid, **params)
    headers = headers.merge("Idempotency-Key" => key) if key
    post "/api/v1/my/semos/outlets/#{outlet.id}/purchases", headers: headers, as: :json, params: { quantity: 1, confirm: true }.merge(params)
  end

  test "the page says what v1 says: price, what is left, the wallet, and the purchase frame" do
    wallet = activate!
    sign_in_as @me
    get "/api/v1/my/semos/outlets/#{@plant.id}"
    assert_response :success
    assert_equal [ "Godet", "Pépinière-école", 100, "Un plant de la pépinière-école.", nil ], page.values_at("title", "pole", "price_cents", "description", "promo_offer")
    assert_equal [ [ "cap", "Plafond commun du pôle : 30 par an · il t'en reste 30" ] ], page["details"].map { _1.values_at("kind", "text") }.map { [ _1, _2.tr(" ", " ") ] }
    assert_equal({ "status" => "active", "balance_cents" => wallet.balance_cents, "spendable_cents" => wallet.balance_cents - wallet.floor_cents },
                 page["wallet"])
    assert_equal "open", page.dig("purchase", "state")
    assert_equal 30, page.dig("purchase", "max_quantity"), "the cap left, under the purchase ceiling"
    assert_equal I18n.t("my_semisto.semos_outlets.confirm", price: "1", pole: "Pépinière-école"), page.dig("purchase", "confirm")
    assert_equal [], page["vouchers"]

    get "/api/v1/my/semos/outlets/#{@day.id}"
    assert_equal [ "stock" ], page["details"].map { _1["kind"] }
    assert_equal 3, page.dig("purchase", "max_quantity")
  end

  test "buying: the voucher, the balance and the stock move; the page reads the voucher back" do
    wallet = activate!
    sign_in_as @me
    assert_difference -> { SemosRedemption.count } => 1, -> { SemosTransferRequest.count } => 1 do
      buy(@day)
    end
    assert_response :created
    the_voucher = SemosRedemption.last
    assert_equal I18n.t("my_semisto.semos_outlets.bought", code: the_voucher.code, pole: "Academy"), body.dig("purchase", "message")
    assert_equal the_voucher.code, body.dig("purchase", "code")
    assert_equal 200, wallet.reload.balance_cents
    assert_equal 2, @day.reload.stock
    voucher = page["vouchers"].sole
    assert_equal [ the_voucher.code, 1, "Journée de module", "Academy", 300, "pending", "À retirer", [] ],
                 voucher.values_at("code", "quantity", "title", "pole", "amount_cents", "status", "status_label", "promo_codes")
    assert_equal 2, page.dig("purchase", "max_quantity")
  end

  test "a visit voucher gives its promo code, as v1" do
    visit = @hub.training_types.create!(name: "Visite de jardin-forêt")
    outlet = @hub.semos_outlets.create!(pole: @academy, title: "Bon visite", price_cents: 200, training_type: visit, promo_amount_cents: 2_000)
    activate!
    sign_in_as @me
    get "/api/v1/my/semos/outlets/#{outlet.id}"
    assert_match(/code promo de 20,00 €, à usage unique, pour t'inscrire à Visite de jardin-forêt/, page["promo_offer"])
    buy(outlet)
    assert_response :created
    voucher = SemosRedemption.last
    assert_equal "C'est fait. Ton code promo SEMOS-#{voucher.code} t'attend ci-dessous : saisis-le en t'inscrivant à Visite de jardin-forêt.", body.dig("purchase", "message")
    promo = page["vouchers"].sole["promo_codes"].sole
    assert_equal [ "SEMOS-#{voucher.code}", false ], promo.values_at("code", "used")
    assert_match(/20,00 € de réduction/, promo["label"])
  end

  test "the refusals of Semos::Purchase, and nothing is written" do
    activate!
    sign_in_as @me
    assert_no_difference -> { SemosRedemption.count } do
      buy(@plant, confirm: false)
      assert_response :unprocessable_content
      assert_equal [ "confirm_required", I18n.t("my_semisto.semos_outlets.confirm_required") ], body["error"].values_at("code", "message")
      buy(@plant, quantity: 0)
      assert_equal [ "purchase_refused", I18n.t("semos.purchase.errors.quantity").upcase_first ], body["error"].values_at("code", "message")
      buy(@day, quantity: 4)
      assert_equal "purchase_refused", body.dig("error", "code")
    end
    buy(@day, quantity: 3) # 9 Semos : 5 − 9 = −4, au-dessus du plancher
    assert_response :created
    assert_no_difference -> { SemosRedemption.count } do
      buy(@plant, quantity: 2) # −6 : sous le plancher
    end
    assert_response :unprocessable_content
    assert_match(/Solde insuffisant/, body.dig("error", "message"))

    get "/api/v1/my/semos/outlets/#{@day.id}"
    assert_equal [ "sold_out", I18n.t("my_semisto.semos_outlets.sold_out") ], page["purchase"].values_at("state", "message")
    assert_nil page.dig("purchase", "confirm")
  end

  test "a replay of the same form buys once and answers with the first voucher; the key cannot buy elsewhere" do
    wallet = activate!
    sign_in_as @me
    key = SecureRandom.uuid
    buy(@day, key: key)
    first = body.dig("purchase", "code")
    assert_no_difference -> { SemosRedemption.count } do
      buy(@day, key: key)
      assert_response :ok
      assert_equal first, body.dig("purchase", "code")
      buy(@plant, key: key)
      assert_response :conflict
      assert_equal "idempotency_key_reused", body.dig("error", "code")
      buy(@day, key: nil)
      assert_response :unprocessable_content
      assert_equal "idempotency_key_required", body.dig("error", "code")
    end
    assert_equal 200, wallet.reload.balance_cents
  end

  test "the purchase frame says why it is closed: no wallet, frozen, not on sale" do
    sign_in_as @me
    get "/api/v1/my/semos/outlets/#{@plant.id}"
    assert_equal [ "no_wallet", I18n.t("marketplace.semisto.no_wallet") ], page["purchase"].values_at("state", "message")
    assert_nil page["wallet"]
    buy(@plant)
    assert_response :not_found
    assert_equal "no_wallet", body.dig("error", "code")

    activate!.freeze_wallet!
    get "/api/v1/my/semos/outlets/#{@plant.id}"
    assert_equal [ "frozen", I18n.t("my_semisto.semos_outlets.frozen") ], page["purchase"].values_at("state", "message")
  end

  test "an outlet off sale stays readable for whoever holds vouchers for it, a 404 otherwise; another hub's outlet is never read" do
    activate!
    sign_in_as @me
    buy(@plant)
    @plant.update!(active: false)
    get "/api/v1/my/semos/outlets/#{@plant.id}"
    assert_response :success
    assert_equal "not_on_sale", page.dig("purchase", "state")
    assert_equal 1, page["vouchers"].size

    @day.update!(active: false)
    get "/api/v1/my/semos/outlets/#{@day.id}"
    assert_response :not_found

    catalunya = hubs(:catalunya)
    pole = catalunya.poles.create!(label: "Viver", canonical_key: "nursery")
    elsewhere = catalunya.semos_outlets.create!(pole: pole, title: "Planter", price_cents: 100)
    get "/api/v1/my/semos/outlets/#{elsewhere.id}"
    assert_response :not_found
    buy(elsewhere)
    assert_response :not_found
  end

  test "money leaves from the screen only: a Bearer token reads the page but gets 403 screen_only" do
    activate!
    token = ApiToken.create!(user: @me, hub: @hub, name: "essai", scopes: [ "projecto" ])
    bearer = { "Authorization" => "Bearer #{token.raw_token}" }
    get "/api/v1/my/semos/outlets/#{@plant.id}", headers: bearer
    assert_response :success
    assert_no_difference -> { SemosRedemption.count } do
      buy(@plant, headers: bearer)
    end
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")

    scoped = ApiToken.create!(user: @me, hub: @hub, name: "finances", scopes: [ "financio" ])
    get "/api/v1/my/semos/outlets/#{@plant.id}", headers: { "Authorization" => "Bearer #{scoped.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end

  test "while impersonating, the page reads but nothing is bought in the member's name" do
    activate!
    admin = person("admin.exemple@exemple.org", "Admin Exemple", @hub)
    admin.update!(superadmin: true)
    sign_in_as admin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @me.id, hub_id: @hub.id }

    get "/api/v1/my/semos/outlets/#{@plant.id}"
    assert_response :success
    assert_no_difference -> { SemosRedemption.count } do
      buy(@plant)
    end
    assert_response :forbidden
    assert_equal [ "impersonation_refused", I18n.t("my_semisto.semos_outlets.impersonation_refused") ], body["error"].values_at("code", "message")
  end

  test "members of the association only; 401 without a session" do
    get "/api/v1/my/semos/outlets/#{@plant.id}"
    assert_response :unauthorized
    # Un compte d'un hub, sans adhésion à l'ASBL.
    other = Hub.create!(name: "Hub d\'essai", slug: "hub-essai").tap(&:ensure_default_structure!)
    outsider = person("ali.produit@exemple.org", "Ali Produit", other)
    outsider.member.member_enrollments.destroy_all
    sign_in_as outsider
    get "/api/v1/my/semos/outlets/#{@plant.id}"
    assert_response :forbidden
    assert_equal "asbl_members_only", body.dig("error", "code")
  end

  test "the marketplace filtered on Semisto carries the wallet and the vouchers, as v1" do
    activate!
    sign_in_as @me
    buy(@day)
    code = body.dig("purchase", "code")
    get "/api/v1/my/marketplace?filter=semisto"
    semos = body.dig("my_marketplace", "semos")
    assert_equal 200, semos.dig("wallet", "balance_cents")
    assert_equal [ code ], semos["vouchers"].map { _1["code"] }
    get "/api/v1/my/marketplace"
    assert_nil body.dig("my_marketplace", "semos")
  end
end
