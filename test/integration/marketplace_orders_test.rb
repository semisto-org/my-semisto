require "test_helper"

# 2026-10-29 — la marketplace des membres, étape 3 : l'échange. L'acheteur
# demande, le vendeur accepte (le stock est réservé) ou refuse, puis l'acheteur
# confirme « Reçu » : les Semos partent, ou le don à Semisto se paie en ligne.
class MarketplaceOrdersTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @buyer = members(:one_member)
    @buyer.update!(name: "Michael Brasseur")
    @seller = members(:two_member)
    @seller.update!(name: "Mohammad Ali")
    @listing = MarketplaceListing.create!(hub: @hub, member: @seller, kind: "product", title: "Confiture de cornouilles",
                                          price_semos: "0,5", donation_euros: "6", unit: "le pot", stock: 3,
                                          location_kind: "pickup", location: "Yvoir", forest_garden_pledge: true)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member) = get("/my/auth/verify", params: { token: MySemisto::Token.login_link(member) })
  def with_stripe_configured
    ENV["STRIPE_SECRET_KEY"] = "sk_test_x"
    ENV["STRIPE_PUBLISHABLE_KEY"] = "pk_test_x"
    yield
  ensure
    ENV.delete("STRIPE_SECRET_KEY")
    ENV.delete("STRIPE_PUBLISHABLE_KEY")
  end

  def wallets! = [ @buyer, @seller ].map { Semos::Wallet.activate!(_1, accepted_version: SemosCharter::VERSION) }

  test "demande, accord du vendeur (stock réservé), puis « Reçu » : les Semos partent à ce moment-là" do
    buyer_wallet, seller_wallet = wallets!
    sign_in_portal(@buyer)
    get "/my/marketplace/#{@listing.id}"
    assert_select "[data-testid=marketplace-request]"

    assert_enqueued_emails 1 do
      post "/my/marketplace/#{@listing.id}/orders", params: { quantity: 2, payment_kind: "semos", message: "Je passe samedi." }
    end
    order = MarketplaceOrder.last
    assert_redirected_to "/my/marketplace/orders/#{order.id}"
    assert_equal [ "requested", 2, "semos", 100, @seller ], [ order.status, order.quantity, order.payment_kind, order.amount_cents, order.seller ]
    assert_equal 3, @listing.reload.stock, "le stock ne bouge pas avant l'accord"
    get "/my/marketplace/#{@listing.id}"
    assert_select "[data-testid=marketplace-open-order]"

    sign_in_portal(@seller)
    get "/my/marketplace/orders"
    assert_select "[data-testid=marketplace-orders-incoming] [data-testid=marketplace-order-row]", 1
    get "/my/marketplace/orders/#{order.id}"
    assert_select "[data-testid=marketplace-order-message]", text: "Je passe samedi."
    patch "/my/marketplace/orders/#{order.id}/accept", params: { seller_note: "Samedi 10 h, au 12 rue du Bois." }
    assert order.reload.accepted?
    assert_equal 1, @listing.reload.stock

    before_buyer = buyer_wallet.balance_cents
    before_seller = seller_wallet.balance_cents
    sign_in_portal(@buyer)
    get "/my/marketplace/orders/#{order.id}"
    assert_select "[data-testid=marketplace-order-seller-note]", text: /12 rue du Bois/
    patch "/my/marketplace/orders/#{order.id}/receive"
    follow_redirect!
    assert_match "les Semos sont versés", response.body
    assert order.reload.received?
    assert_equal before_buyer - 100, buyer_wallet.balance_cents
    assert_equal before_seller + 100, seller_wallet.balance_cents
    assert_equal "transfer", order.semos_entry.kind
    assert_equal "Marketplace : Confiture de cornouilles", order.semos_entry.memo
  end

  test "plus que le stock, sa propre annonce, ou un geste de l'autre partie : refusés" do
    sign_in_portal(@buyer)
    post "/my/marketplace/#{@listing.id}/orders", params: { quantity: 4, payment_kind: "semos" }
    follow_redirect!
    assert_match "il n&#39;en reste que 3", response.body
    assert_equal 0, MarketplaceOrder.count

    sign_in_portal(@seller)
    post "/my/marketplace/#{@listing.id}/orders", params: { quantity: 1 }
    follow_redirect!
    assert_match "c&#39;est ton annonce", response.body

    order = MarketplaceOrder.request!(listing: @listing, buyer: @buyer, quantity: 1, payment_kind: "semos")
    sign_in_portal(@buyer)
    patch "/my/marketplace/orders/#{order.id}/accept"
    assert_response :not_found
    assert order.reload.requested?
  end

  test "refus avec un mot, et annulation qui rend le stock" do
    refused = MarketplaceOrder.request!(listing: @listing, buyer: @buyer, quantity: 1, payment_kind: "semos")
    sign_in_portal(@seller)
    assert_enqueued_emails 1 do
      patch "/my/marketplace/orders/#{refused.id}/refuse", params: { seller_note: "Plus de pots cette semaine." }
    end
    assert_equal [ "refused", "Plus de pots cette semaine." ], refused.reload.values_at(:status, :seller_note)

    order = MarketplaceOrder.request!(listing: @listing, buyer: @buyer, quantity: 2, payment_kind: "semos")
    order.accept!
    assert_equal 1, @listing.reload.stock
    sign_in_portal(@buyer)
    patch "/my/marketplace/orders/#{order.id}/cancel"
    assert_equal "cancelled", order.reload.status
    assert_equal @buyer, order.cancelled_by
    assert_equal 3, @listing.reload.stock
    perform_enqueued_jobs
    assert_equal [ @seller.email ], ActionMailer::Base.deliveries.last.to
  end

  test "en don : « Reçu » ouvre le paiement Stripe, le paiement confirmé clôt l'échange et entre en compta comme un don" do
    order = MarketplaceOrder.request!(listing: @listing, buyer: @buyer, quantity: 1, payment_kind: "donation")
    assert_equal 600, order.amount_cents
    order.accept!

    fake = Struct.new(:id, :url).new("cs_mkt_1", "https://checkout.stripe.com/c/pay/cs_mkt_1")
    captured = nil
    sign_in_portal(@buyer)
    with_stripe_configured do
      stub_singleton(Stripe::Checkout::Session, :create, ->(params) { captured = params; fake }) do
        post "/my/marketplace/orders/#{order.id}/pay", params: { method: "bancontact" }
      end
    end
    assert_redirected_to "https://checkout.stripe.com/c/pay/cs_mkt_1"
    assert_equal 600, captured[:line_items].first[:price_data][:unit_amount]
    assert_match "Don à Semisto\u00A0: Confiture de cornouilles", captured[:line_items].first[:price_data][:product_data][:name]
    payment = order.payments.sole
    assert_equal [ "pending", "cs_mkt_1" ], payment.values_at(:status, :stripe_checkout_session_id)

    payment.mark_paid!(payment_intent_id: "pi_mkt_1")
    assert order.reload.received?
    revenue = Revenue.where(hub: @hub).order(:id).last
    assert_equal [ "Dons", "don", 600 ], revenue.values_at(:category, :origine_interne, :contribution_cents)
  end

  test "location : des dates, les journées comptées, et pas deux locations acceptées qui se chevauchent" do
    tool = MarketplaceListing.create!(hub: @hub, member: @seller, kind: "rental", title: "Taille-haie", price_semos: "2",
                                      location_kind: "pickup", location: "Yvoir", forest_garden_pledge: true)
    other = Member.create!(email: "lou@example.com", name: "Lou Petit", locale: "fr", portal_enabled: true, portal_enabled_at: Time.current)
    @hub.member_enrollments.create!(member: other, structure: @hub.structures.first, status: "active")
    from = Date.current + 3

    sign_in_portal(@buyer)
    get "/my/marketplace/#{tool.id}"
    assert_select "[data-testid=marketplace-order-starts-on]"
    assert_select "[data-testid=marketplace-order-quantity]", 0
    post "/my/marketplace/#{tool.id}/orders", params: { starts_on: from.iso8601, ends_on: (from + 1).iso8601, quantity: 9 }
    order = MarketplaceOrder.last
    assert_equal [ from, from + 1, 2, 400 ], order.values_at(:starts_on, :ends_on, :quantity, :amount_cents),
      "la quantité se déduit des dates, jamais du formulaire"
    get "/my/marketplace/orders/#{order.id}"
    assert_select "[data-testid=marketplace-order-period]", text: /\ADu .+ \(2 journées\)\z/

    refused = [ [ nil, nil, "choisis les dates" ], [ (Date.current - 1).iso8601, nil, "dans le passé" ],
                [ from.iso8601, (from - 1).iso8601, "doit suivre" ], [ from.iso8601, (from + 120).iso8601, "99 journées" ] ]
    refused.each do |starts, ends, message|
      error = assert_raises(MarketplaceOrder::Refused) do
        MarketplaceOrder.request!(listing: tool, buyer: other, starts_on: starts, ends_on: ends)
      end
      assert_match message, error.message
    end

    # Deux demandes sur la même période : la première acceptée bloque la seconde.
    rival = MarketplaceOrder.request!(listing: tool, buyer: other, starts_on: from + 1, ends_on: from + 4)
    order.accept!
    error = assert_raises(MarketplaceOrder::Refused) { rival.accept! }
    assert_match "déjà loué", error.message
    assert rival.reload.requested?
    error = assert_raises(MarketplaceOrder::Refused) do
      MarketplaceOrder.request!(listing: tool, buyer: other, starts_on: from, ends_on: from)
    end
    assert_match "déjà loué", error.message
    after = MarketplaceOrder.request!(listing: tool, buyer: other, starts_on: from + 2, ends_on: from + 2)
    assert_equal 1, after.quantity

    sign_in_portal(other)
    get "/my/marketplace/#{tool.id}"
    assert_select "[data-testid=marketplace-booked] li", 1

    # Annulée, la location libère ses dates.
    order.cancel!(by: @buyer)
    assert rival.accept!.accepted?
  end
end
