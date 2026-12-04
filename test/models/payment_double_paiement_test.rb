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

  def session_stripe(statut) = Struct.new(:status).new(statut)

  test "un second lien de solde est refusé tant que le premier est payable" do
    premier = @participant.create_balance_payment!
    assert_equal [ 12_000, "pending" ], [ premier.amount_cents, premier.status ]

    erreur = assert_raises(Participant::BalancePaymentRefused) { @participant.create_balance_payment! }
    assert_equal :pending_payment_exists, erreur.code
    assert_equal 1, @participant.payments.count

    premier.cancel!
    assert @participant.create_balance_payment!, "un lien annulé ne bloque plus"
  end

  test "un échéancier bloque le lien de solde : ses échéances portent les leurs" do
    PaymentPlan.define!(@participant, [ { amount_cents: 12_000, due_on: Date.current + 30 } ])
    erreur = assert_raises(Participant::BalancePaymentRefused) { @participant.reload.create_balance_payment! }
    assert_equal :payment_plan_exists, erreur.code
  end

  test "rien de dû : nil, avant toute autre règle" do
    @participant.payments.create!(amount_cents: 12_000, status: "paid", paid_at: Time.current)
    assert_nil @participant.create_balance_payment!
  end

  test "annuler : la session Stripe ouverte est expirée, le lien ne se paie plus" do
    lien = @participant.payments.create!(amount_cents: 12_000, status: "pending", stripe_checkout_session_id: "cs_1")
    expirees = []
    stub_singleton(Stripe::Checkout::Session, :retrieve, ->(_id) { session_stripe("open") }) do
      stub_singleton(Stripe::Checkout::Session, :expire, ->(id) { expirees << id }) { lien.cancel! }
    end
    assert_equal [ "cs_1" ], expirees
    assert lien.reload.cancelled?
    assert_not lien.payable?
  end

  test "un virement déjà lancé par le lien ne s'annule pas ; Stripe muet non plus" do
    lien = @participant.payments.create!(amount_cents: 12_000, status: "pending", stripe_checkout_session_id: "cs_2")
    erreur = assert_raises(Payment::NotCancellable) do
      stub_singleton(Stripe::Checkout::Session, :retrieve, ->(_id) { session_stripe("complete") }) { lien.cancel! }
    end
    assert_equal :transfer_in_flight, erreur.code

    erreur = assert_raises(Payment::NotCancellable) do
      stub_singleton(Stripe::Checkout::Session, :retrieve, ->(_id) { raise Stripe::APIConnectionError, "injoignable" }) { lien.cancel! }
    end
    assert_equal :stripe_unreachable, erreur.code
    assert_equal "pending", lien.reload.status
  end

  test "ni un paiement encaissé, ni le paiement d'une échéance ne s'annulent ici" do
    paye = @participant.payments.create!(amount_cents: 5_000, status: "paid", paid_at: Time.current)
    assert_equal :not_pending, assert_raises(Payment::NotCancellable) { paye.cancel! }.code

    plan = PaymentPlan.define!(@participant, [ { amount_cents: 7_000, due_on: Date.current + 30 } ])
    echeance = plan.payment_installments.first.payment
    assert_equal :installment_payment, assert_raises(Payment::NotCancellable) { echeance.cancel! }.code
  end

  test "un virement qui arrive malgré tout sur un lien annulé reste encaissé (webhook)" do
    lien = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    lien.cancel!
    assert lien.mark_paid!(payment_intent_id: "pi_1")
    assert lien.reload.paid?
  end

  # Les courses : deux copies chargées du MÊME paiement, comme deux requêtes
  # simultanées. La copie périmée passe le contrôle d'entrée ; seul le relu sous
  # verrou l'arrête.
  test "course : un paiement encaissé par une autre requête n'est jamais réécrit en annulé" do
    lien = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    perimee = Payment.find(lien.id)
    Payment.find(lien.id).mark_paid!(payment_intent_id: "pi_course")

    erreur = assert_raises(Payment::NotCancellable) { perimee.cancel! }
    assert_equal :not_pending, erreur.code
    lien.reload
    assert lien.paid?
    assert lien.paid_at.present?
  end

  test "course : un lien annulé par une autre requête ne se marque pas payé à la main" do
    lien = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    perimee = Payment.find(lien.id)
    Payment.find(lien.id).cancel!

    assert_raises(Payment::CancelledPayment) { perimee.mark_paid!(by_hand: true) }
    lien.reload
    assert lien.cancelled?
    assert_nil lien.paid_at
  end

  test "course : une session Checkout ouverte pendant l'annulation la fait refuser" do
    lien = @participant.payments.create!(amount_cents: 12_000, status: "pending", stripe_checkout_session_id: "cs_1")
    # Pendant que Stripe expire cs_1, la personne ouvre une nouvelle session.
    ouverture = ->(_id) { Payment.find(lien.id).update!(stripe_checkout_session_id: "cs_2") }
    erreur = assert_raises(Payment::NotCancellable) do
      stub_singleton(Stripe::Checkout::Session, :retrieve, ->(_id) { session_stripe("open") }) do
        stub_singleton(Stripe::Checkout::Session, :expire, ouverture) { lien.cancel! }
      end
    end
    assert_equal :checkout_in_progress, erreur.code
    assert_equal "pending", lien.reload.status
  end

  test "course : un Checkout lancé sur une copie périmée d'un lien annulé n'ouvre aucune session" do
    lien = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    perimee = Payment.find(lien.id)
    Payment.find(lien.id).cancel!

    creees = []
    session = stub_singleton(Stripe::Checkout::Session, :create, ->(params) { creees << params }) do
      perimee.start_checkout!(method: "card", success_url: "https://exemple.org/ok", cancel_url: "https://exemple.org/ko")
    end
    assert_nil session
    assert_empty creees
    assert lien.reload.cancelled?
  end

  test "un webhook rejoué ne repasse jamais payé un paiement remboursé" do
    paye = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    paye.mark_paid!(payment_intent_id: "pi_rembourse")
    paye.refund!(manual: true)

    assert_not Payment.find(paye.id).mark_paid!(payment_intent_id: "pi_rembourse")
    assert_equal "refunded", paye.reload.status
    assert_equal 0, @participant.reload.paid_cents
  end

  test "un lien annulé payé quand même : encaissé, et le trop-perçu se voit sur la ligne de la session" do
    lien = @participant.payments.create!(amount_cents: 12_000, status: "pending")
    @participant.payments.create!(amount_cents: 12_000, status: "paid", paid_at: Time.current)
    lien.cancel!
    assert lien.mark_paid!(payment_intent_id: "pi_tard")

    ligne = AcademySessionResource.ligne(@participant.recording.reload, true)
    assert_equal "settled", ligne[:paiement][:etat]
    assert_equal 12_000, ligne[:paiement][:trop_percu_cents]
  end
end
