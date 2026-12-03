require "test_helper"

# Rembourser un paiement — le GESTE `Payment#refund!` : émis chez Stripe quand le
# paiement y est passé (clé d'idempotence, compta écrite sans attendre le webhook,
# qui devient un no-op), `manual:` pour un remboursement fait depuis la banque, et
# un refus qui DIT pourquoi dans les autres cas. Le statut `refunded` existait depuis
# le début ; rien ne le posait.
class PaymentRefundTest < ActiveSupport::TestCase
  FakeRefund = Struct.new(:id, :charge, :amount)

  setup do
    @hub = hubs(:wallonie)
    contact = @hub.contacts.create!(kind: "person", first_name: "Sami", last_name: "Refund", email: "sami-refund@example.com")
    @participant = Participant.create!(contact: contact, status: "registered", source: "manual")
    @never = ->(*_args) { flunk "Stripe ne doit pas être appelé" }
  end

  def stripe_payment(intent: "pi_refund_1")
    @participant.payments.create!(amount_cents: 35000, status: "paid", paid_at: Time.current, stripe_payment_intent_id: intent)
  end

  test "un paiement Stripe encaissé se rembourse chez Stripe, en entier, avec une clé d'idempotence" do
    payment = stripe_payment
    captured = nil
    create = ->(params, opts = {}) { captured = [ params, opts ]; FakeRefund.new("re_1", "ch_1", 35000) }

    stub_singleton(Stripe::Refund, :create, create) { payment.refund! }

    assert_equal "pi_refund_1", captured[0][:payment_intent]
    assert_equal payment.id, captured[0][:metadata][:payment_id]
    assert_nil captured[0][:amount], "remboursement INTÉGRAL : aucun montant partiel envoyé"
    assert_equal "payment-#{payment.id}-refund", captured[1][:idempotency_key]
    payment.reload
    assert payment.refunded?
    assert_equal "re_1", payment.stripe_refund_id
    assert_not_nil payment.refunded_at
  end

  test "la compta reçoit la transaction négative à rapprocher, et le webhook rejoué n'en ajoute pas" do
    payment = stripe_payment(intent: "pi_refund_2")
    StripeLedger.account_for(@hub)
    create = ->(*_a) { FakeRefund.new("re_2", "ch_2", 35000) }

    assert_difference -> { Transaction.count }, 1 do
      stub_singleton(Stripe::Refund, :create, create) { payment.refund! }
    end
    tx = StripeLedger.account_for(@hub).transactions.order(:id).last
    assert_equal(-35000, tx.amount_cents)
    assert_equal "unmatched", tx.status
    assert_includes tx.memo, "[stripe-refund:ch_2]"
    assert_includes tx.memo, payment.description

    # Le webhook `charge.refunded` arrive ensuite avec le même charge : no-op.
    assert_no_difference -> { Transaction.count } do
      StripeLedger.record_refund!(charge_id: "ch_2", amount_cents: 35000, date: Date.current)
    end
  end

  test "manual: true enregistre un remboursement fait depuis la banque, sans appeler Stripe" do
    payment = @participant.payments.create!(amount_cents: 12000, status: "paid", paid_at: Time.current)
    stub_singleton(Stripe::Refund, :create, @never) { payment.refund!(manual: true) }
    payment.reload
    assert payment.refunded?
    assert_nil payment.stripe_refund_id
    assert_not_nil payment.refunded_at
  end

  test "un paiement encaissé hors Stripe ne se rembourse pas d'ici sans manual" do
    payment = @participant.payments.create!(amount_cents: 12000, status: "paid", paid_at: Time.current)
    error = assert_raises(Payment::NotRefundable) do
      stub_singleton(Stripe::Refund, :create, @never) { payment.refund! }
    end
    assert_equal I18n.t("academio.payments.errors.no_stripe"), error.message
    assert payment.reload.paid?
  end

  test "seul un paiement encaissé se rembourse : en attente ou déjà remboursé → refus" do
    pending = @participant.payments.create!(amount_cents: 12000, status: "pending", stripe_payment_intent_id: "pi_pending")
    assert_raises(Payment::NotRefundable) { stub_singleton(Stripe::Refund, :create, @never) { pending.refund! } }
    assert_equal "pending", pending.reload.status

    refunded = @participant.payments.create!(amount_cents: 12000, status: "refunded", stripe_payment_intent_id: "pi_done")
    assert_raises(Payment::NotRefundable) { stub_singleton(Stripe::Refund, :create, @never) { refunded.refund!(manual: true) } }
  end

  test "un refus de Stripe laisse le paiement encaissé, dit un refus en français, garde les mots de Stripe au journal" do
    payment = stripe_payment(intent: "pi_refund_3")
    boom = ->(*_a) { raise Stripe::InvalidRequestError.new("Charge ch_3 has already been refunded.", "charge") }
    error = assert_raises(Payment::NotRefundable) do
      stub_singleton(Stripe::Refund, :create, boom) { payment.refund! }
    end
    assert_equal I18n.t("academio.payments.errors.stripe"), error.message
    assert_no_match(/ch_3/, error.message)
    assert payment.reload.paid?
    assert_nil payment.stripe_refund_id
  end
end
