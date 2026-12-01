require "test_helper"

# Échéancier (2026-10-20) — payer en plusieurs fois, suivi échéance par
# échéance. Le cas d'origine : 120 € tout de suite, 400 € le 5 décembre, 200 €
# le 5 février, 180 € le 5 mars (Focus sur mon jardin-forêt, mars 2027).
class PaymentPlanEcheancierTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = @hub.users.first
    activity = Project.create!(hub: @hub, name: "Focus", kind: "academy", creator: @user)
    list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Camille", email: "camille@example.com")
    @participant = Recording.compose!(bucket: activity, creator: @user, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "manual")).recordable
  end

  def rows
    [ { amount_cents: 12_000, due_on: Date.new(2026, 10, 20) },
      { amount_cents: 40_000, due_on: Date.new(2026, 12, 5) },
      { amount_cents: 20_000, due_on: Date.new(2027, 2, 5) },
      { amount_cents: 18_000, due_on: Date.new(2027, 3, 5) } ]
  end

  test "quatre échéances, un paiement en attente chacune, libellés par défaut" do
    plan = PaymentPlan.define!(@participant, rows)

    assert_equal %w[Acompte Échéance\ 2 Échéance\ 3 Solde], plan.payment_installments.map(&:label)
    assert_equal 90_000, plan.total_cents
    assert_equal [ 12_000, 40_000, 20_000, 18_000 ], plan.payment_installments.map { |i| i.payment.amount_cents }
    assert plan.payment_installments.all? { |i| i.payment.status == "pending" }
    assert_equal %w[deposit balance balance balance], plan.payment_installments.map { |i| i.payment.kind }
    assert_equal 4, @participant.payments.where(status: "pending").count
  end

  test "remplacer l'échéancier retire les paiements en attente, garde ce qui est encaissé" do
    # L'acompte réclamé par le formulaire, puis réglé ; un autre resté en attente.
    @participant.payments.create!(amount_cents: 12_000, status: "paid", kind: "deposit", paid_at: Time.current)
    @participant.payments.create!(amount_cents: 78_000, status: "pending", kind: "balance")

    plan = PaymentPlan.define!(@participant, rows)

    assert_equal :paid, plan.payment_installments.first.state(Date.new(2026, 10, 21))
    assert_nil plan.payment_installments.first.payment, "couverte par l'acompte déjà encaissé : aucun paiement à réclamer"
    assert_equal [ 40_000, 20_000, 18_000 ], @participant.payments.where(status: "pending").order(:id).pluck(:amount_cents)
    assert_equal 78_000, plan.outstanding_cents
  end

  test "un paiement Stripe en cours n'est jamais retiré" do
    @participant.payments.create!(amount_cents: 12_000, status: "pending", kind: "deposit", stripe_checkout_session_id: "cs_test_1")
    PaymentPlan.define!(@participant, rows)
    assert @participant.payments.exists?(stripe_checkout_session_id: "cs_test_1")
  end

  test "cocher « payée » encaisse le paiement de l'échéance ; le décocher le remet en attente" do
    plan = PaymentPlan.define!(@participant, rows)
    second = plan.payment_installments.second

    second.mark_paid!
    assert second.payment.reload.paid?
    assert_equal :paid, second.state
    assert_equal 40_000, @participant.paid_cents
    assert second.unmarkable?

    second.unmark_paid!
    assert_equal "pending", second.payment.reload.status
    assert_equal 0, @participant.paid_cents
    assert_raises(PaymentInstallment::NotMarkable) { second.unmark_paid! }
  end

  test "le virement rapproché en banque coche l'échéance tout seul" do
    plan = PaymentPlan.define!(@participant, rows)
    plan.payment_installments.second.payment.mark_paid! # ce que fait `reconcile_with_payment!`

    plan = @participant.reload.payment_plan
    assert_equal [ :upcoming, :paid, :upcoming, :upcoming ], plan.payment_installments.map { |i| i.state(Date.new(2026, 10, 1)) }
    assert_raises(PaymentInstallment::NotMarkable) { plan.payment_installments.second.unmark_paid! }
  end

  test "un paiement encodé à part couvre les échéances dans l'ordre et retire leurs paiements en attente" do
    plan = PaymentPlan.define!(@participant, rows)
    @participant.payments.create!(amount_cents: 60_000, status: "paid", kind: "full", paid_at: Time.current)

    plan = @participant.reload.payment_plan
    first, second, third, fourth = plan.payment_installments
    assert first.paid?
    assert second.paid?
    assert_equal 12_000, third.remaining_cents, "120 € + 400 € couverts, il reste 80 € de 200 €"
    assert_equal :partial, third.state(Date.new(2026, 11, 1))
    assert_nil first.payment
    assert_nil second.payment
    assert_equal [ 12_000, 18_000 ], [ third.payment.amount_cents, fourth.payment.amount_cents ]
  end

  test "une échéance passée et non réglée est en retard" do
    plan = PaymentPlan.define!(@participant, rows)
    assert_equal :overdue, plan.payment_installments.first.state(Date.new(2026, 10, 25))
    assert plan.overdue?(Date.new(2026, 10, 25))
  end

  test "un échéancier vide est refusé" do
    assert_raises(PaymentPlan::Invalid) { PaymentPlan.define!(@participant, [ { amount_cents: 0 } ]) }
  end

  test "retirer l'échéancier retire ses paiements en attente, pas ce qui est encaissé" do
    plan = PaymentPlan.define!(@participant, rows)
    plan.payment_installments.first.mark_paid!
    plan.remove!

    assert_nil @participant.reload.payment_plan
    assert_equal [ [ "paid", 12_000 ] ], @participant.payments.pluck(:status, :amount_cents)
  end
end
