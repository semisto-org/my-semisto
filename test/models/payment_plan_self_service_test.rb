require "test_helper"

# Étalement en self-service (2026-12-16) : la personne choisit au formulaire de
# payer en mensualités égales (6 au plus, 50 € au moins chacune), le même jour
# du mois, l'écart d'arrondi sur la première.
class PaymentPlanSelfServiceTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = @hub.users.first
    activity = Project.create!(hub: @hub, name: "Focus", kind: "academy", creator: @user)
    list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Camille", email: "camille@exemple.org")
    @participant = Recording.compose!(bucket: activity, creator: @user, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "form")).recordable
  end

  test "le nombre de mensualités : 6 au plus, 50 € au moins chacune" do
    assert_equal 6, PaymentPlan.self_service_max_count(98_000)
    assert_equal 3, PaymentPlan.self_service_max_count(15_000)
    assert_equal 1, PaymentPlan.self_service_max_count(9_999)
  end

  test "mensualités égales en euros ronds, l'écart sur la première, même jour du mois" do
    rows = PaymentPlan.self_service_rows(98_000, 3, start: Date.new(2026, 12, 31))
    assert_equal [ 32_800, 32_600, 32_600 ], rows.map { |r| r[:amount_cents] }
    assert_equal 98_000, rows.sum { |r| r[:amount_cents] }
    assert_equal [ Date.new(2026, 12, 31), Date.new(2027, 1, 31), Date.new(2027, 2, 28) ], rows.map { |r| r[:due_on] }
    assert_equal "Mensualité 1 sur 3", rows.first[:label]
  end

  test "poser l'échéancier du formulaire : self-service, engagement horodaté, une mensualité à payer chacune" do
    plan = PaymentPlan.define_self_service!(@participant, count: 4, amount_cents: 60_000, start: Date.new(2026, 12, 16))

    assert plan.self_service?
    assert_not_nil plan.commitment_accepted_at
    assert_equal [ 15_000 ] * 4, plan.payment_installments.map(&:amount_cents)
    assert_equal plan.payment_installments.first, plan.first_due_installment
    assert_equal "pending", plan.first_due_installment.payment.status
    assert_not plan.auto_debit?, "aucun moyen de paiement retenu tant que la première n'est pas payée"
  end

  test "un montant déjà réglé (bon cadeau) entre en première ligne sans date" do
    plan = PaymentPlan.define_self_service!(@participant, count: 2, amount_cents: 20_000, already_paid_cents: 5_000,
                                            start: Date.new(2026, 12, 16))
    assert_equal [ nil, Date.new(2026, 12, 16), Date.new(2027, 1, 16) ], plan.payment_installments.map(&:due_on)
    assert_equal "Déjà réglé", plan.payment_installments.first.label
  end

  test "trop de mensualités pour le montant : refusé" do
    assert_raises(PaymentPlan::Invalid) { PaymentPlan.define_self_service!(@participant, count: 3, amount_cents: 12_000) }
    assert_raises(PaymentPlan::Invalid) { PaymentPlan.define_self_service!(@participant, count: 7, amount_cents: 98_000) }
    assert_raises(PaymentPlan::Invalid) { PaymentPlan.define_self_service!(@participant, count: 1, amount_cents: 98_000) }
  end
end
