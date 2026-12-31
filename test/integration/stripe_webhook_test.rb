require "test_helper"

# Webhook Stripe du flux de paiement en ligne (payment_intent.succeeded). Non
# authentifié, idempotent via l'id du PaymentIntent. Sans STRIPE_WEBHOOK_SECRET
# (cas des tests), l'événement est accepté sans vérification de signature.
class StripeWebhookTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper

  setup do
    @hub = hubs(:wallonie)
    contact = @hub.contacts.create!(kind: "person", first_name: "Alice", email: "alice@example.com")
    @participant = Participant.create!(contact: contact, status: "registered", source: "manual")
    @payment = @participant.payments.create!(amount_cents: 12000, status: "pending",
      stripe_payment_intent_id: "pi_abc")
  end

  def post_event(payload)
    post public_stripe_webhook_path, params: payload.to_json,
      headers: { "Content-Type" => "application/json" }
  end

  test "payment_intent.succeeded marque le Payment payé (matché par l'intent id)" do
    post_event(type: "payment_intent.succeeded", data: { object: { id: "pi_abc" } })
    assert_response :ok
    assert @payment.reload.paid?
    assert_not_nil @payment.paid_at
  end

  test "repli par metadata.payment_id si l'intent id ne matche pas" do
    payment = @participant.payments.create!(amount_cents: 3000, status: "pending")
    post_event(type: "payment_intent.succeeded",
      data: { object: { id: "pi_new", metadata: { payment_id: payment.id } } })
    assert_response :ok
    assert payment.reload.paid?
    assert_equal "pi_new", payment.stripe_payment_intent_id
  end

  test "rejeu du webhook = idempotent (reste payé, pas d'erreur)" do
    post_event(type: "payment_intent.succeeded", data: { object: { id: "pi_abc" } })
    first_paid_at = @payment.reload.paid_at
    post_event(type: "payment_intent.succeeded", data: { object: { id: "pi_abc" } })
    assert_response :ok
    assert_equal first_paid_at.to_i, @payment.reload.paid_at.to_i
  end

  test "un type d'événement non géré est ignoré (200, aucun changement)" do
    post_event(type: "payment_intent.payment_failed", data: { object: { id: "pi_abc" } })
    assert_response :ok
    assert_not @payment.reload.paid?
  end

  test "un PaymentIntent inconnu est ignoré proprement" do
    post_event(type: "payment_intent.succeeded", data: { object: { id: "pi_unknown" } })
    assert_response :ok
    assert_not @payment.reload.paid?
  end

  # ── Stripe Checkout (formulaire d'inscription : Bancontact, carte, virement) ──

  test "checkout.session.completed payé (carte/Bancontact) marque le Payment payé" do
    payment = @participant.payments.create!(amount_cents: 29000, status: "pending",
      stripe_checkout_session_id: "cs_123")
    post_event(type: "checkout.session.completed",
      data: { object: { id: "cs_123", payment_status: "paid", payment_intent: "pi_cs" } })
    assert_response :ok
    assert payment.reload.paid?
    assert_equal "pi_cs", payment.stripe_payment_intent_id
  end

  test "checkout.session.completed impayé (virement en attente) ne marque rien" do
    payment = @participant.payments.create!(amount_cents: 29000, status: "pending",
      stripe_checkout_session_id: "cs_transfer")
    post_event(type: "checkout.session.completed",
      data: { object: { id: "cs_transfer", payment_status: "unpaid" } })
    assert_response :ok
    assert_not payment.reload.paid?
  end

  test "checkout.session.async_payment_succeeded (virement reçu) marque le Payment payé" do
    payment = @participant.payments.create!(amount_cents: 29000, status: "pending",
      stripe_checkout_session_id: "cs_transfer")
    post_event(type: "checkout.session.async_payment_succeeded",
      data: { object: { id: "cs_transfer", payment_status: "paid", payment_intent: "pi_tr" } })
    assert_response :ok
    assert payment.reload.paid?
  end

  test "checkout.session.async_payment_failed laisse le Payment en attente" do
    payment = @participant.payments.create!(amount_cents: 29000, status: "pending",
      stripe_checkout_session_id: "cs_fail")
    post_event(type: "checkout.session.async_payment_failed",
      data: { object: { id: "cs_fail", payment_status: "unpaid" } })
    assert_response :ok
    assert_equal "pending", payment.reload.status
  end

  test "checkout : repli par metadata.payment_id si la session n'est pas connue" do
    payment = @participant.payments.create!(amount_cents: 5000, status: "pending")
    post_event(type: "checkout.session.completed",
      data: { object: { id: "cs_other", payment_status: "paid", metadata: { payment_id: payment.id } } })
    assert_response :ok
    assert payment.reload.paid?
  end
  # ── Epic #355 (P3) — paiement d'une cotisation ASBL par le même webhook ────
  test "checkout.session.completed paye la cotisation : fee paid + email de confirmation" do
    member = Member.create!(email: "cotise@example.com", name: "Coti Sante", locale: "fr")
    enrollment = MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.current)
    fee = enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "pending")
    payment = Payment.create!(payable: fee, amount_cents: 2000, kind: "full", status: "pending",
      stripe_checkout_session_id: "cs_fee")

    assert_enqueued_emails 1 do
      post_event(type: "checkout.session.completed",
        data: { object: { id: "cs_fee", payment_status: "paid", payment_intent: "pi_fee" } })
    end
    assert_response :ok
    assert payment.reload.paid?
    fee.reload
    assert fee.paid?
    assert_not_nil fee.paid_at
    assert_equal "paid_online", fee.source
  end

  test "rejeu du webhook cotisation : pas de second email, paid_at stable" do
    member = Member.create!(email: "rejeu@example.com", name: "Re Jeu", locale: "fr")
    enrollment = MemberEnrollment.create!(member: member, hub: @hub, status: "active", joined_on: Date.current)
    fee = enrollment.membership_fees.create!(hub: @hub, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31),
      amount_cents: 2000, source: "paid_online", status: "pending")
    Payment.create!(payable: fee, amount_cents: 2000, kind: "full", status: "pending",
      stripe_checkout_session_id: "cs_rejeu")

    post_event(type: "checkout.session.completed",
      data: { object: { id: "cs_rejeu", payment_status: "paid" } })
    first_paid_at = fee.reload.paid_at

    assert_no_enqueued_emails do
      post_event(type: "checkout.session.completed",
        data: { object: { id: "cs_rejeu", payment_status: "paid" } })
    end
    assert_equal first_paid_at.to_i, fee.reload.paid_at.to_i
  end

  # ── Compta automatique (StripeLedger) ──

  test "payout.paid écrit le virement interne écarté sur le compte Stripe" do
    StripeLedger.account_for(@hub)
    post_event(type: "payout.paid",
      data: { object: { id: "po_webhook", amount: 34965, arrival_date: Time.utc(2026, 7, 3).to_i } })
    assert_response :ok
    tx = StripeLedger.account_for(@hub).transactions.order(:id).last
    assert_equal(-34965, tx.amount_cents)
    assert_equal "ignored", tx.status
    assert_includes tx.memo, "[stripe-payout:po_webhook]"
  end

  # Le 31/08/2026, Stripe a PRÉLEVÉ 276 € sur Triodos pour renflouer un solde
  # négatif. Seule la balance transaction du payout le dit (+27 600) : le webhook
  # la lit, et le miroir garde le signe.
  test "payout.paid inverse : le montant signé vient de la balance transaction" do
    StripeLedger.account_for(@hub)
    read = Struct.new(:amount).new(27_600)
    stub_singleton(Stripe, :configured?, -> { true }) do
      stub_singleton(Stripe::BalanceTransaction, :retrieve, ->(id) { id == "txn_inverse" ? read : raise("id inattendu") }) do
        post_event(type: "payout.paid",
          data: { object: { id: "po_inverse", amount: 27_600, balance_transaction: "txn_inverse",
                            arrival_date: Time.utc(2026, 8, 31).to_i } })
      end
    end
    assert_response :ok
    tx = StripeLedger.account_for(@hub).transactions.order(:id).last
    assert_equal 27_600, tx.amount_cents
    assert_match "renflouer", tx.memo
  end

  test "topup.succeeded écrit la recharge du solde, virement interne écarté" do
    StripeLedger.account_for(@hub)
    post_event(type: "topup.succeeded",
      data: { object: { id: "tu_webhook", amount: 70_000, created: Time.utc(2026, 8, 28).to_i, description: "SEMISTO.ORG ACADEMY" } })
    assert_response :ok
    tx = StripeLedger.account_for(@hub).transactions.order(:id).last
    assert_equal 70_000, tx.amount_cents
    assert_equal "ignored", tx.status
    assert_includes tx.memo, "[stripe-topup:tu_webhook]"
  end

  test "charge.refunded écrit une transaction négative à rapprocher" do
    StripeLedger.account_for(@hub)
    post_event(type: "charge.refunded",
      data: { object: { id: "ch_webhook", amount_refunded: 12600, created: Time.utc(2026, 7, 4).to_i } })
    assert_response :ok
    tx = StripeLedger.account_for(@hub).transactions.order(:id).last
    assert_equal(-12600, tx.amount_cents)
    assert_equal "unmatched", tx.status
  end
  # ── Étalement en self-service (2026-12-16) : le prélèvement SEPA conclut par webhook ──

  def sepa_installment_in_flight
    user = @hub.users.first
    activity = Project.create!(hub: @hub, name: "Focus", kind: "academy", creator: user)
    list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Sam", email: "sam@exemple.org")
    participant = Recording.compose!(bucket: activity, creator: user, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "form")).recordable
    plan = PaymentPlan.define_self_service!(participant, count: 2, amount_cents: 20_000, start: Date.current - 1.month)
    plan.update!(stripe_customer_id: "cus_x", stripe_payment_method_id: "pm_sepa", stripe_payment_method_type: "sepa_debit")
    installment = plan.payment_installments.second
    installment.update!(debit_status: "processing", debit_attempts: 1)
    installment.payment.update!(stripe_payment_intent_id: "pi_sepa")
    installment
  end

  test "prélèvement SEPA réussi : la mensualité est payée et notée prélevée" do
    installment = sepa_installment_in_flight
    post_event(type: "payment_intent.succeeded", data: { object: { id: "pi_sepa" } })
    assert_response :ok
    assert installment.reload.paid?
    assert_equal "succeeded", installment.debit_status
  end

  test "prélèvement SEPA rejeté : noté refusé avec son motif, la personne reçoit un lien" do
    installment = sepa_installment_in_flight
    assert_enqueued_emails 1 do
      post_event(type: "payment_intent.payment_failed",
        data: { object: { id: "pi_sepa", last_payment_error: { message: "Compte clôturé" } } })
    end
    assert_response :ok
    assert_equal "failed", installment.reload.debit_status
    assert_equal "Compte clôturé", installment.debit_failure_reason
    assert_not installment.paid?
  end
end
