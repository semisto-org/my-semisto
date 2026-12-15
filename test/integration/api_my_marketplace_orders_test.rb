require "test_helper"

# v2, les échanges de la marketplace (`/api/v1/my/marketplace/exchanges`), jumeaux
# de `MySemisto::MarketplaceOrdersController`. Ce que ce banc gèle :
# - « Je prends » depuis la page de l'annonce : ce qu'elle montre pour demander,
#   la demande (quantité, mode de paiement, un mot), l'email au vendeur, les refus ;
# - « Mes échanges » en deux, l'échange lu par ses deux parties seulement ;
# - accepter (stock réservé), refuser, annuler (stock rendu), chacun son geste ;
# - « Reçu » en Semos ne part qu'une fois (clé par formulaire, rejeu = premier
#   résultat, course perdue relue), l'email après le commit ;
# - « Reçu » en don : Stripe Checkout comme la v1 ;
# - un geste de l'écran : refusé à un jeton Bearer, en prise d'identité, d'ailleurs.
# Personnes fictives.
class ApiMyMarketplaceOrdersTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @buyer_user = users(:two)
    @seller_user = users(:one)
    @buyer = @buyer_user.member
    @seller = @seller_user.member
    @buyer.update!(name: "Léa Exemple")
    @seller.update!(name: "Camille Fictive")
    @listing = MarketplaceListing.create!(hub: @hub, member: @seller, kind: "product", title: "Confiture de cornouilles",
                                          price_semos: "0,5", donation_euros: "6", unit: "le pot", stock: 3,
                                          location_kind: "pickup", location: "Yvoir", forest_garden_pledge: true)
  end

  def body = JSON.parse(response.body)
  # The French texts carry non-breaking spaces before « : » and « ! ».
  def plain(text) = text.to_s.tr("\u00a0\u202f", "  ")
  def write(verb, path, headers: ORIGIN, **params) = send(verb, "/api/v1/my/marketplace/#{path}", params:, headers:, as: :json)
  def wallets! = [ @buyer, @seller ].map { Semos::Wallet.activate!(_1, accepted_version: SemosCharter::VERSION) }
  def order!(kind = "semos", quantity: 2) = MarketplaceOrder.request!(listing: @listing, buyer: @buyer, quantity: quantity, payment_kind: kind)

  def receive(order, key: SecureRandom.uuid)
    write :patch, "exchanges/#{order.id}/receive", headers: ORIGIN.merge(key ? { "Idempotency-Key" => key } : {})
  end

  def with_stripe_configured
    ENV["STRIPE_SECRET_KEY"] = "sk_test_x"
    ENV["STRIPE_PUBLISHABLE_KEY"] = "pk_test_x"
    yield
  ensure
    ENV.delete("STRIPE_SECRET_KEY")
    ENV.delete("STRIPE_PUBLISHABLE_KEY")
  end

  test "the listing page says how to ask: quantity up to the stock, the payment kinds, the seller's first name" do
    sign_in_as @buyer_user
    get "/api/v1/my/marketplace/listings/#{@listing.id}"
    request = body.dig("marketplace_listing_page", "request")
    assert_equal [ 3, false, false, nil, [] ], request.values_at("max_quantity", "sold_out", "rental", "open_order", "booked")
    assert_equal %w[semos donation], request["payment_kinds"].map { _1["value"] }
    assert_equal "0,5 Semos le pot", request["payment_kinds"].first["label"]
    assert_equal "Un mot pour Camille", request["message_label"]

    sign_in_as @seller_user
    get "/api/v1/my/marketplace/listings/#{@listing.id}"
    assert_nil body.dig("marketplace_listing_page", "request"), "nothing to ask on one's own listing"
  end

  test "ask: the seller is told, the stock waits for the answer, and the listing page shows my open request" do
    sign_in_as @buyer_user
    assert_enqueued_emails 1 do
      write :post, "listings/#{@listing.id}/exchanges", quantity: 2, payment_kind: "semos", message: "Je passe samedi."
    end
    assert_response :created
    assert_equal "Ta demande est envoyée à Camille Fictive.", body.dig("marketplace_order", "message")
    order = MarketplaceOrder.find(body.dig("marketplace_order", "id"))
    assert_equal [ "requested", 2, "semos", 100, @seller, "Je passe samedi." ],
                 [ order.status, order.quantity, order.payment_kind, order.amount_cents, order.seller, order.message ]
    assert_equal 3, @listing.reload.stock

    get "/api/v1/my/marketplace/listings/#{@listing.id}"
    open = body.dig("marketplace_listing_page", "request", "open_order")
    assert_equal [ order.id, "Tu as déjà une demande pour cette annonce : en attente du vendeur." ], [ open["id"], plain(open["text"]) ]
  end

  test "the model's refusals come back with their v1 sentence" do
    sign_in_as @buyer_user
    write :post, "listings/#{@listing.id}/exchanges", quantity: 4, payment_kind: "semos"
    assert_response :unprocessable_content
    assert_equal [ "order_refused", "Il n'en reste que 3", "quantity" ], body["error"].values_at("code", "message", "field"),
                 "the screen says it next to the quantity"

    rental = MarketplaceListing.create!(hub: @hub, member: @seller, kind: "rental", title: "Grelinette", price_semos: "1",
                                        location_kind: "pickup", location: "Yvoir", forest_garden_pledge: true)
    write :post, "listings/#{rental.id}/exchanges", starts_on: (Date.current - 1).iso8601, payment_kind: "semos"
    assert_equal "dates", body.dig("error", "field")

    sign_in_as @seller_user
    write :post, "listings/#{@listing.id}/exchanges", quantity: 1, payment_kind: "semos"
    assert_equal "C'est ton annonce", body.dig("error", "message")
    assert_nil body.dig("error", "field"), "a refusal of no field names none"
    assert_equal 0, MarketplaceOrder.count
  end

  test "« Mes échanges » in two, and an exchange is read by its two parties only" do
    order = order!
    sign_in_as @buyer_user
    get "/api/v1/my/marketplace/exchanges"
    assert_response :success
    lists = body["marketplace_orders"]
    assert_empty lists["incoming"]
    row = lists["outgoing"].sole
    assert_equal [ order.id, "buyer", "Confiture de cornouilles", 2, "Camille Fictive", "1 Semos", "En attente du vendeur" ],
                 [ row["id"], row["role"], row.dig("listing", "title"), row["quantity"], row.dig("other", "name"), row["price"], row["status_label"] ]

    sign_in_as @seller_user
    get "/api/v1/my/marketplace/exchanges/#{order.id}"
    page = body["marketplace_order"]
    assert_equal "Demande de Léa Exemple", page["heading"]
    assert_equal "Un mot pour Léa (facultatif)", page.dig("gestures", "answer", "note_label")
    assert page.dig("gestures", "cancel")
    assert_nil page.dig("gestures", "receive")

    outsider = User.create!(email_address: "noe.fictif@exemple.org", password: "password")
    outsider.member.update!(name: "Noé Fictif", city: "")
    Membership.create!(user: outsider, hub: @hub, role: "member")
    assert outsider.member.reload.asbl_member?
    sign_in_as outsider
    get "/api/v1/my/marketplace/exchanges/#{order.id}"
    assert_response :not_found
  end

  test "accept reserves the stock and tells the buyer; the buyer cannot answer for the seller" do
    order = order!
    sign_in_as @buyer_user
    write :patch, "exchanges/#{order.id}/accept"
    assert_response :not_found
    assert order.reload.requested?

    sign_in_as @seller_user
    assert_enqueued_emails 1 do
      write :patch, "exchanges/#{order.id}/accept", seller_note: "Passe samedi matin."
    end
    assert_response :success
    assert_equal [ "accepted", "Tu as accepté. L'acheteur est prévenu par email." ], body["marketplace_order"].values_at("status", "flash")
    assert_equal 1, @listing.reload.stock
    assert_equal "Passe samedi matin.", order.reload.seller_note
    write :patch, "exchanges/#{order.id}/refuse"
    assert_response :unprocessable_content
    assert_equal "Cette demande a déjà reçu une réponse", body.dig("error", "message")
  end

  test "refuse, then cancel by the buyer gives the reserved stock back" do
    refused = order!(quantity: 1)
    sign_in_as @seller_user
    write :patch, "exchanges/#{refused.id}/refuse", seller_note: "Plus de pots."
    assert_equal "refused", body.dig("marketplace_order", "status")

    order = order!
    order.accept!
    assert_equal 1, @listing.reload.stock
    sign_in_as @buyer_user
    write :patch, "exchanges/#{order.id}/cancel"
    assert_response :success
    assert_equal "cancelled", body.dig("marketplace_order", "status")
    assert_equal 3, @listing.reload.stock
  end

  test "« Reçu » in Semos: the transfer leaves once, the seller is told after the commit, a replay gives the first result" do
    buyer_wallet, seller_wallet = wallets!
    order = order!
    order.accept!
    sign_in_as @buyer_user
    get "/api/v1/my/marketplace/exchanges/#{order.id}"
    assert_equal "Reçu : verser 1 Semos à Camille", plain(body.dig("marketplace_order", "gestures", "receive", "label"))
    before = [ buyer_wallet.balance_cents, seller_wallet.balance_cents ]
    key = SecureRandom.uuid
    assert_difference -> { SemosEntry.count }, 1 do
      assert_enqueued_emails 1 do
        receive(order, key: key)
        assert_response :success
        assert_equal [ "received", "C'est fait : les Semos sont versés. Merci !" ], [ body.dig("marketplace_order", "status"), plain(body.dig("marketplace_order", "flash")) ]
        receive(order, key: key)
        assert_response :success, "a replay answers with the first result"
        assert_equal "received", body.dig("marketplace_order", "status")
      end
    end
    assert_equal [ before[0] - 100, before[1] + 100 ], [ buyer_wallet.reload.balance_cents, seller_wallet.reload.balance_cents ]

    receive(order)
    assert_response :unprocessable_content, "another key on a received exchange: the v1 refusal"
    assert_equal "Cet échange n'attend pas de confirmation de réception", body.dig("error", "message")
  end

  test "a concurrent replay that lost the race reads its key again and answers with the first result" do
    wallets!
    order = order!
    order.accept!
    sign_in_as @buyer_user
    key = SecureRandom.uuid
    receive(order, key: key)
    first = body["marketplace_order"]

    # It looked up its key before the first « Reçu » committed, then met the
    # order's lock: the order is received now, and its key is there.
    calls = 0
    real = SemosTransferRequest.method(:previous)
    stub_singleton(SemosTransferRequest, :previous, ->(member, k) { (calls += 1) == 1 ? nil : real.call(member, k) }) do
      assert_no_difference -> { SemosEntry.count } do
        receive(order, key: key)
      end
    end
    assert_response :success
    assert_equal first, body["marketplace_order"]
  end

  test "« Reçu » without a key, a key from another exchange, or refused by the ledger: nothing leaves" do
    wallets!
    order = order!
    order.accept!
    sign_in_as @buyer_user
    assert_no_difference -> { SemosEntry.count } do
      receive(order, key: nil)
    end
    assert_equal "idempotency_key_required", body.dig("error", "code")

    other = MarketplaceOrder.request!(listing: @listing, buyer: @buyer, quantity: 1, payment_kind: "semos")
    other.accept!
    key = SecureRandom.uuid
    receive(other, key: key)
    assert_response :success
    assert_no_difference -> { SemosEntry.count } do
      receive(order, key: key)
    end
    assert_response :conflict
    assert_equal "idempotency_key_reused", body.dig("error", "code")
    assert order.reload.accepted?

    SemosAccount.wallet_of(@buyer).freeze_wallet!
    assert_no_difference -> { SemosEntry.count } do
      receive(order)
    end
    assert_response :unprocessable_content
    assert_equal "order_refused", body.dig("error", "code")
    assert order.reload.accepted?, "a ledger refusal leaves the exchange accepted, as in v1"
  end

  test "« Reçu » as a donation: Stripe Checkout as in v1, with the v1 return page" do
    order = order!("donation", quantity: 1)
    order.accept!
    fake = Struct.new(:id, :url).new("cs_mkt_api", "https://checkout.stripe.com/c/pay/cs_mkt_api")
    captured = nil
    sign_in_as @buyer_user
    get "/api/v1/my/marketplace/exchanges/#{order.id}"
    assert_match "6,00 €", body.dig("marketplace_order", "gestures", "pay", "hint")
    with_stripe_configured do
      stub_singleton(Stripe::Checkout::Session, :create, ->(params) { captured = params; fake }) do
        write :post, "exchanges/#{order.id}/pay", method: "card"
      end
    end
    assert_response :success
    assert_equal "https://checkout.stripe.com/c/pay/cs_mkt_api", body.dig("marketplace_order", "checkout_url")
    assert_equal 600, captured[:line_items].first[:price_data][:unit_amount]
    assert_match %r{/my/marketplace/orders/#{order.id}\?paid=1\z}, captured[:success_url]
    assert_equal [ "pending", "cs_mkt_api" ], order.payments.sole.values_at(:status, :stripe_checkout_session_id)

    get "/api/v1/my/marketplace/exchanges/#{order.id}", params: { paid: 1 }
    assert_match "Merci !", plain(body.dig("marketplace_order", "payment_pending"))
  end

  test "writes come from the screen only: Bearer, another origin, impersonation" do
    order = order!
    token = ApiToken.create!(user: @seller_user, hub: @hub, name: "essai", scopes: [ "projecto" ])
    bearer = { "Authorization" => "Bearer #{token.raw_token}" }
    get "/api/v1/my/marketplace/exchanges", headers: bearer
    assert_response :success
    write :patch, "exchanges/#{order.id}/accept", headers: bearer
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")

    sign_in_as @seller_user
    write :patch, "exchanges/#{order.id}/accept", headers: { "Origin" => "https://ailleurs.exemple.org" }
    assert_equal "cross_origin", body.dig("error", "code")
    assert order.reload.requested?

    @seller_user.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @buyer_user.id, hub_id: @hub.id }
    get "/api/v1/my/marketplace/exchanges/#{order.id}"
    assert_response :success
    write :patch, "exchanges/#{order.id}/cancel"
    assert_response :forbidden
    assert_equal "impersonation_refused", body.dig("error", "code")
    assert order.reload.requested?
  end

  test "the screen's paths leave the token API alone: my/marketplace/orders is still MarketplaceOrdersController" do
    order!
    token = ApiToken.create!(user: @seller_user, hub: @hub, name: "essai", scopes: [ "projecto" ])
    get "/api/v1/my/marketplace/orders", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    assert_equal "api/v1/marketplace_orders", request.params[:controller]
    assert_kind_of Array, body["marketplace_orders"], "the token API's list, not the screen's two lists"
    assert_equal "api/v1/my_marketplace_orders",
                 Rails.application.routes.recognize_path("/api/v1/my/marketplace/exchanges")[:controller]
  end

  test "members of the association only" do
    # Un compte d'un hub, sans adhésion à l'ASBL.
    product = Hub.create!(name: "Hub d\'essai", slug: "hub-essai").tap(&:ensure_default_structure!)
    outsider = User.create!(email_address: "ali.produit@exemple.org", password: "password")
    outsider.member.update!(name: "Ali Produit", city: "")
    Membership.create!(user: outsider, hub: product, role: "member")
    outsider.member.member_enrollments.destroy_all
    sign_in_as outsider
    get "/api/v1/my/marketplace/exchanges"
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")
  end
end
