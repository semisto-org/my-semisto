require "test_helper"

class PaymentTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    contact = @hub.contacts.create!(kind: "person", first_name: "Sami", email: "sami@example.com")
    @participant = Participant.create!(contact: contact, status: "registered", source: "manual")
  end

  test "un pay_token non devinable est généré à la création" do
    payment = @participant.payments.create!(amount_cents: 5000, status: "pending")
    assert payment.pay_token.present?
    assert_operator payment.pay_token.length, :>=, 20
  end

  test "payable? = en attente avec un montant positif" do
    assert @participant.payments.create!(amount_cents: 5000, status: "pending").payable?
    # Un paiement d'inscription à zéro ne s'enregistre plus ; s'il en reste un
    # d'avant, il ne se paie pas en ligne.
    assert_not @participant.payments.build(amount_cents: 0, status: "pending").payable?
    assert_raises(ActiveRecord::RecordInvalid) { @participant.payments.create!(amount_cents: 0, status: "pending") }
    assert_not @participant.payments.create!(amount_cents: 5000, status: "paid").payable?
  end

  test "mark_paid! passe le paiement à paid et mémorise le PaymentIntent" do
    payment = @participant.payments.create!(amount_cents: 5000, status: "pending")
    assert payment.mark_paid!(payment_intent_id: "pi_123")
    assert payment.paid?
    assert_equal "pi_123", payment.stripe_payment_intent_id
    assert_not_nil payment.paid_at
  end

  test "mark_paid! est idempotent (rejeu du webhook)" do
    payment = @participant.payments.create!(amount_cents: 5000, status: "pending")
    payment.mark_paid!(payment_intent_id: "pi_123")
    paid_at = payment.paid_at
    assert_not payment.mark_paid!(payment_intent_id: "pi_999") # no-op
    assert_equal "pi_123", payment.reload.stripe_payment_intent_id
    assert_equal paid_at.to_i, payment.paid_at.to_i
  end

  # ── start_checkout! (Stripe Checkout depuis le formulaire d'inscription) ──

  FakeSession = Struct.new(:id, :url)

  test "start_checkout! crée une session Bancontact et mémorise son id" do
    payment = @participant.payments.create!(amount_cents: 29000, status: "pending")
    captured = nil
    stub = ->(params) { captured = params; FakeSession.new("cs_new", "https://stripe.example/cs_new") }
    session = stub_singleton(Stripe::Checkout::Session, :create, stub) do
      payment.start_checkout!(method: "bancontact", success_url: "https://x/ok", cancel_url: "https://x/ko")
    end
    assert_equal "cs_new", session.id
    assert_equal "cs_new", payment.reload.stripe_checkout_session_id
    assert_equal "bancontact", payment.payment_method
    assert_equal [ "bancontact" ], captured[:allowed_payment_method_types]
    assert_equal 29000, captured.dig(:line_items, 0, :price_data, :unit_amount)
    assert_equal "sami@example.com", captured[:customer_email]
    assert_equal payment.id, captured.dig(:metadata, :payment_id)
  end

  test "start_checkout! en virement crée un Customer et passe par customer_balance (SEPA, IBAN FR)" do
    payment = @participant.payments.create!(amount_cents: 12000, status: "pending")
    captured = nil
    customer_params = nil
    fake_customer = Struct.new(:id).new("cus_test_1")
    session_stub = ->(params) { captured = params; FakeSession.new("cs_tr", "https://stripe.example/cs_tr") }
    customer_stub = ->(params) { customer_params = params; fake_customer }
    stub_singleton(Stripe::Customer, :create, customer_stub) do
      stub_singleton(Stripe::Checkout::Session, :create, session_stub) do
        payment.start_checkout!(method: "transfer", success_url: "https://x/ok", cancel_url: "https://x/ko")
      end
    end
    # customer_balance exige un Customer existant (customer_creation ne suffit pas).
    assert_equal "sami@example.com", customer_params[:email]
    assert_equal "cus_test_1", captured[:customer]
    assert_nil captured[:customer_email], "customer_email est incompatible avec customer"
    assert_nil captured[:customer_creation]
    assert_equal [ "customer_balance" ], captured[:allowed_payment_method_types]
    assert_equal "bank_transfer", captured.dig(:payment_method_options, :customer_balance, :funding_type)
    # BE n'est pas supporté par Stripe pour l'IBAN virtuel de réception (DE/FR/IE/NL).
    assert_equal "FR", captured.dig(:payment_method_options, :customer_balance, :bank_transfer, :eu_bank_transfer, :country)
  end

  test "start_checkout! refuse un mode inconnu ou un paiement non payable" do
    payment = @participant.payments.create!(amount_cents: 12000, status: "pending")
    assert_nil payment.start_checkout!(method: "paypal", success_url: "https://x", cancel_url: "https://x")
    paid = @participant.payments.create!(amount_cents: 12000, status: "paid")
    assert_nil paid.start_checkout!(method: "card", success_url: "https://x", cancel_url: "https://x")
  end

  test "start_checkout! renvoie nil si Stripe échoue (l'inscription reste valide)" do
    payment = @participant.payments.create!(amount_cents: 12000, status: "pending")
    boom = ->(_params) { raise Stripe::StripeError, "boom" }
    result = stub_singleton(Stripe::Checkout::Session, :create, boom) do
      payment.start_checkout!(method: "card", success_url: "https://x", cancel_url: "https://x")
    end
    assert_nil result
    assert_nil payment.reload.stripe_checkout_session_id
  end

  # ── #704 — une seule session Checkout vivante par paiement ────────────────
  # Changer de moyen de paiement crée une NOUVELLE session. La précédente ne doit
  # pas rester ouverte en parallèle… sauf si elle est déjà `complete` en attente
  # d'un virement : les coordonnées sont parties chez la personne et les fonds
  # peuvent arriver des jours plus tard.

  FakeStatusSession = Struct.new(:id, :status)

  def switch_payment_method(payment, previous_status:)
    expired = []
    retrieve = ->(id) { FakeStatusSession.new(id, previous_status) }
    expire = ->(id) { expired << id }
    stub_singleton(Stripe::Checkout::Session, :retrieve, retrieve) do
      stub_singleton(Stripe::Checkout::Session, :expire, expire) do
        stub_singleton(Stripe::Checkout::Session, :create, ->(_p) { FakeSession.new("cs_2", "https://stripe.example/cs_2") }) do
          payment.start_checkout!(method: "card", success_url: "https://x/ok", cancel_url: "https://x/ko")
        end
      end
    end
    expired
  end

  test "une session Checkout encore OUVERTE est expirée quand on change de mode" do
    payment = @participant.payments.create!(amount_cents: 29000, status: "pending",
      stripe_checkout_session_id: "cs_1")

    assert_equal [ "cs_1" ], switch_payment_method(payment, previous_status: "open")
    assert_equal "cs_2", payment.reload.stripe_checkout_session_id
  end

  test "une session COMPLETE (virement en attente) n'est JAMAIS invalidée" do
    payment = @participant.payments.create!(amount_cents: 29000, status: "pending",
      stripe_checkout_session_id: "cs_1")

    assert_empty switch_payment_method(payment, previous_status: "complete"),
      "les instructions de virement sont déjà parties — expirer la session perdrait les fonds"
  end

  test "l'échec du ménage Stripe ne bloque JAMAIS le nouveau paiement" do
    payment = @participant.payments.create!(amount_cents: 29000, status: "pending",
      stripe_checkout_session_id: "cs_1")
    boom = ->(_id) { raise Stripe::StripeError, "boom" }

    session = stub_singleton(Stripe::Checkout::Session, :retrieve, boom) do
      stub_singleton(Stripe::Checkout::Session, :create, ->(_p) { FakeSession.new("cs_2", "https://stripe.example/cs_2") }) do
        payment.start_checkout!(method: "card", success_url: "https://x/ok", cancel_url: "https://x/ko")
      end
    end
    assert_equal "cs_2", session.id
  end

  # ── 2026-12-24 : comment l'argent est arrivé ──────────────────────────────

  test "payé par Stripe garde le moyen du Checkout ; marqué à la main, il s'oublie" do
    en_ligne = @participant.payments.create!(amount_cents: 5000, status: "pending", payment_method: "bancontact")
    en_ligne.mark_paid!(payment_intent_id: "pi_moyen")
    assert_equal "bancontact", en_ligne.reload.method_key

    a_la_main = @participant.payments.create!(amount_cents: 5000, status: "pending", payment_method: "bancontact")
    a_la_main.mark_paid!(by_hand: true)
    assert_nil a_la_main.reload.payment_method
    assert_equal "other", a_la_main.method_key

    rapproche = @participant.payments.create!(amount_cents: 5000, status: "pending")
    rapproche.mark_paid!(payment_method: "transfer")
    assert_equal "transfer", rapproche.reload.method_key
  end

  test "un ancien paiement Stripe lit le moyen du formulaire, sinon « en ligne »" do
    payment = @participant.payments.create!(amount_cents: 5000, status: "paid", stripe_payment_intent_id: "pi_ancien")
    assert_equal "online", payment.method_key
    @participant.update!(form_data: { "payment_method" => "card" })
    assert_equal "card", payment.reload.method_key
    assert_not payment.tap { |p| p.payment_method = "paypal" }.valid?
  end
end
