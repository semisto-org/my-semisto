require "test_helper"

# Rembourser depuis la fiche d'inscription (ISC-643) : la section « Paiements » liste
# l'encaissé, le bouton porte une confirmation, et le geste est celui du modèle —
# Stripe quand le paiement y est passé, « marquer remboursé » sinon.
class ParticipantsRefundTest < ActionDispatch::IntegrationTest
  FakeRefund = Struct.new(:id, :charge, :amount)

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @activity = Project.create!(hub: @hub, name: "Cursus 2026-2027", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: ParticipantCategory.new(label: "Cursus complet", price_cents: 360000)).recordable
    contact = @hub.contacts.create!(kind: "person", first_name: "Gilles", last_name: "Duboisier", email: "gilles@example.com")
    @recording = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, participant_category: @cat, status: "registered", source: "manual"),
      title: "Gilles Duboisier")
    @participant = @recording.recordable
  end

  test "la fiche liste les paiements et propose de rembourser l'encaissé Stripe, avec confirmation" do
    stripe = @participant.payments.create!(amount_cents: 35000, kind: "deposit", status: "paid", paid_at: Time.current, stripe_payment_intent_id: "pi_web")
    @participant.payments.create!(amount_cents: 325000, kind: "balance", status: "pending")

    get edit_participant_path(@recording, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=payments] [data-testid=payment-row]", 2
    assert_select "[data-testid=payment-row][data-payment-status=paid]", text: /350,00.*Acompte.*Encaissé.*Stripe/m
    assert_select "[data-testid=payment-row][data-payment-status=pending]", text: /3.?250,00.*Solde.*En attente/m
    assert_select "form[action='#{refund_payment_participant_path(@recording, payment_id: stripe.id, ancienne: 1)}'][data-turbo-confirm*='irréversible']" do
      assert_select "button[data-testid=payment-refund]", text: I18n.t("academio.payments.refund")
    end
    assert_select "[data-testid=payment-refund-manual]", 0
  end

  test "rembourser via Stripe depuis la fiche : le paiement passe remboursé et la fiche le montre" do
    payment = @participant.payments.create!(amount_cents: 35000, kind: "deposit", status: "paid", paid_at: Time.current, stripe_payment_intent_id: "pi_web2")
    create = ->(*_a) { FakeRefund.new("re_web", "ch_web", 35000) }

    stub_singleton(Stripe::Refund, :create, create) do
      post refund_payment_participant_path(@recording, payment_id: payment.id, ancienne: 1)
    end
    assert_redirected_to edit_participant_path(@recording, ancienne: 1)
    assert_equal I18n.t("flash.payments.refunded", amount: "350,00 €"), flash[:notice]
    assert payment.reload.refunded?
    assert_equal "re_web", payment.stripe_refund_id

    follow_redirect!
    assert_select "[data-testid=payment-row][data-payment-status=refunded]", text: /Remboursé/
    assert_select "[data-testid=payment-refund]", 0
  end

  test "un paiement hors Stripe se marque remboursé (fait depuis la banque), sans appel Stripe" do
    payment = @participant.payments.create!(amount_cents: 35000, kind: "deposit", status: "paid", paid_at: Time.current)
    get edit_participant_path(@recording, ancienne: 1)
    assert_select "form[action='#{refund_payment_participant_path(@recording, payment_id: payment.id, manual: 1, ancienne: 1)}']" do
      assert_select "button[data-testid=payment-refund-manual]", text: I18n.t("academio.payments.refund_manual")
    end

    never = ->(*_a) { flunk "Stripe ne doit pas être appelé" }
    stub_singleton(Stripe::Refund, :create, never) do
      post refund_payment_participant_path(@recording, payment_id: payment.id, manual: 1)
    end
    assert_redirected_to edit_participant_path(@recording)
    assert payment.reload.refunded?
  end

  test "un refus (déjà remboursé) revient sur la fiche avec la raison, sans rien changer" do
    payment = @participant.payments.create!(amount_cents: 35000, kind: "deposit", status: "refunded", refunded_at: Time.current)
    post refund_payment_participant_path(@recording, payment_id: payment.id, manual: 1)
    assert_redirected_to edit_participant_path(@recording)
    assert_equal I18n.t("academio.payments.errors.not_paid"), flash[:alert]
  end

  test "le paiement d'une autre inscription est introuvable par cette fiche" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Autre", email: "autre@example.com")
    autre = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, participant_category: @cat, status: "registered", source: "manual"),
      title: "Autre").recordable
    payment = autre.payments.create!(amount_cents: 35000, kind: "deposit", status: "paid", paid_at: Time.current, stripe_payment_intent_id: "pi_autre")

    post refund_payment_participant_path(@recording, payment_id: payment.id)
    assert_response :not_found
    assert payment.reload.paid?
  end
end
