require "test_helper"

# Jamais deux paiements pour un même dû : un lien de paiement ouvert de plus (deux
# onglets, un appel d'API) ou à côté d'un échéancier se refuse en le nommant, et
# un lien devenu inutile (l'argent est arrivé autrement) s'annule explicitement,
# sans jamais perdre un virement déjà lancé chez Stripe.
class PaymentDoublePaiementTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @activity = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                             recordable: ParticipantCategory.new(label: "Adulte", price_cents: 12_000)).recordable
    contact = @hub.contacts.create!(kind: "person", first_name: "Alice", email: "alice@exemple.org")
    @participant = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                                      recordable: Participant.new(contact: contact, participant_category: cat, status: "registered", source: "manual"),
                                      title: "Alice").recordable
  end

  def session_stripe(status) = Struct.new(:status).new(status)

  test "un second lien de solde est refusé tant que le premier est payable" do
    first = @participant.create_balance_payment!
    assert_equal [ 12_000, "pending" ], [ first.amount_cents, first.status ]

    error = assert_raises(Participant::BalancePaymentRefused) { @participant.create_balance_payment! }
    assert_equal :pending_payment_exists, error.code
    assert_equal 1, @participant.payments.count

    first.cancel!
    assert @participant.create_balance_payment!, "un lien annulé ne bloque plus"
  end

  test "un échéancier bloque le lien de solde : ses échéances portent les leurs" do
    PaymentPlan.define!(@participant, [ { amount_cents: 12_000, due_on: Date.current + 30 } ])
    error = assert_raises(Participant::BalancePaymentRefused) { @participant.reload.create_balance_payment! }
    assert_equal :payment_plan_exists, error.code
  end

  test "rien de dû : nil, avant toute autre règle" do
    @participant.payments.create!(amount_cents: 12_000, status: "paid", paid_at: Time.current)
    assert_nil @participant.create_balance_payment!
  end

  test "annuler : la session Stripe ouverte est expirée, le lien ne se paie plus" do
    link = @participant.payments.create!(amount_cents: 12_000, status: "pending", stripe_checkout_session_id: "cs_1")
    expired = []
    stub_singleton(Stripe::Checkout::Session, :retrieve, ->(_id) { session_stripe("open") }) do
      stub_singleton(Stripe::Checkout::Session, :expire, ->(id) { expired << id }) { link.cancel! }
    end
    assert_equal [ "cs_1" ], expired
    assert link.reload.cancelled?
    assert_not link.payable?
  end

  test "un virement déjà lancé par le lien ne s'annule pas ; Stripe muet non plus" do
    link = @participant.payments.create!(amount_cents: 12_000, status: "pending", stripe_checkout_session_id: "cs_2")
    error = assert_raises(Payment::NotCancellable) do
      stub_singleton(Stripe::Checkout::Session, :retrieve, ->(_id) { session_stripe("complete") }) { link.cancel! }
    end
    assert_equal :transfer_in_flight, error.code

    error = assert_raises(Payment::NotCancellable) do
      stub_singleton(Stripe::Checkout::Session, :retrieve, ->(_id) { raise Stripe::APIConnectionError, "injoignable" }) { link.cancel! }
    end
    assert_equal :stripe_unreachable, error.code
    assert_equal "pending", link.reload.status
  end

  test "ni un paiement encaissé, ni le paiement d'une échéance ne s'annulent ici" do
    paid = @participant.payments.create!(amount_cents: 5_000, status: "paid", paid_at: Time.current)
    assert_equal :not_pending, assert_raises(Payment::NotCancellable) { paid.cancel! }.code

    plan = PaymentPlan.define!(@participant, [ { amount_cents: 7_000, due_on: Date.current + 30 } ])
    due_date = plan.payment_installments.first.payment
    assert_equal :installment_payment, assert_raises(Payment::NotCancellable) { due_date.cancel! }.code
  end

  test "un virement qui arrive malgré tout sur un lien annulé reste encaissé (webhook)" do
    link = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    link.cancel!
    assert link.mark_paid!(payment_intent_id: "pi_1")
    assert link.reload.paid?
  end

  # Les courses : deux copies chargées du MÊME paiement, comme deux requêtes
  # simultanées. La copie périmée passe le contrôle d'entrée ; seul le relu sous
  # verrou l'arrête.
  test "course : un paiement encaissé par une autre requête n'est jamais réécrit en annulé" do
    link = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    expired = Payment.find(link.id)
    Payment.find(link.id).mark_paid!(payment_intent_id: "pi_course")

    error = assert_raises(Payment::NotCancellable) { expired.cancel! }
    assert_equal :not_pending, error.code
    link.reload
    assert link.paid?
    assert link.paid_at.present?
  end

  test "course : un lien annulé par une autre requête ne se marque pas payé à la main" do
    link = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    expired = Payment.find(link.id)
    Payment.find(link.id).cancel!

    assert_raises(Payment::CancelledPayment) { expired.mark_paid!(by_hand: true) }
    link.reload
    assert link.cancelled?
    assert_nil link.paid_at
  end

  test "course : une session Checkout ouverte pendant l'annulation la fait refuser" do
    link = @participant.payments.create!(amount_cents: 12_000, status: "pending", stripe_checkout_session_id: "cs_1")
    # Pendant que Stripe expire cs_1, la personne ouvre une nouvelle session.
    opening = ->(_id) { Payment.find(link.id).update!(stripe_checkout_session_id: "cs_2") }
    error = assert_raises(Payment::NotCancellable) do
      stub_singleton(Stripe::Checkout::Session, :retrieve, ->(_id) { session_stripe("open") }) do
        stub_singleton(Stripe::Checkout::Session, :expire, opening) { link.cancel! }
      end
    end
    assert_equal :checkout_in_progress, error.code
    assert_equal "pending", link.reload.status
  end

  test "course : un Checkout lancé sur une copie périmée d'un lien annulé n'ouvre aucune session" do
    link = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    expired = Payment.find(link.id)
    Payment.find(link.id).cancel!

    created = []
    session = stub_singleton(Stripe::Checkout::Session, :create, ->(params) { created << params }) do
      expired.start_checkout!(method: "card", success_url: "https://exemple.org/ok", cancel_url: "https://exemple.org/ko")
    end
    assert_nil session
    assert_empty created
    assert link.reload.cancelled?
  end

  test "un webhook rejoué ne repasse jamais payé un paiement remboursé" do
    paid = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    paid.mark_paid!(payment_intent_id: "pi_rembourse")
    paid.refund!(manual: true)

    assert_not Payment.find(paid.id).mark_paid!(payment_intent_id: "pi_rembourse")
    assert_equal "refunded", paid.reload.status
    assert_equal 0, @participant.reload.paid_cents
  end

  test "un lien annulé payé quand même : encaissé, et le trop-perçu se voit sur la ligne de la session" do
    link = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    @participant.payments.create!(amount_cents: 12_000, status: "paid", paid_at: Time.current)
    link.cancel!
    assert link.mark_paid!(payment_intent_id: "pi_tard")

    row = AcademySessionResource.ligne(@participant.recording.reload, true)
    assert_equal "settled", row[:paiement][:etat]
    assert_equal 12_000, row[:paiement][:trop_percu_cents]
  end
end
