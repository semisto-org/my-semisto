require "test_helper"

# Prélèvement automatique des mensualités (2026-12-16). Stripe est simulé :
# une carte répond tout de suite, un prélèvement SEPA reste « en cours » et le
# webhook conclut. Décision de Michael : la place n'est jamais retirée.
class AcademioInstallmentDebitsTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  Intent = Struct.new(:id, :status, :last_payment_error, keyword_init: true)

  setup do
    @hub = hubs(:wallonie)
    @user = @hub.users.first
    activity = Project.create!(hub: @hub, name: "Focus", kind: "academy", creator: @user)
    list = activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Camille", email: "camille@exemple.org")
    @participant = Recording.compose!(bucket: activity, creator: @user, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "form")).recordable
    @plan = PaymentPlan.define_self_service!(@participant, count: 3, amount_cents: 45_000, start: Date.new(2026, 12, 16))
    @plan.first_due_installment.payment.mark_paid!
    @plan.update!(stripe_customer_id: "cus_test", stripe_payment_method_id: "pm_card", stripe_payment_method_type: "card",
                  payment_method_label: "Visa •••• 4242")
    @second = @plan.payment_installments.second
    @calls = []
  end

  def with_stripe(intent = nil, raise_error: nil, &block)
    create = lambda do |params, opts = {}|
      @calls << [ params, opts ]
      raise raise_error if raise_error

      intent
    end
    stub_singleton(Stripe, :configured?, -> { true }) do
      stub_singleton(Stripe::PaymentIntent, :create, create, &block)
    end
  end

  test "rien ne part avant l'échéance" do
    with_stripe(Intent.new(id: "pi_1", status: "succeeded")) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 15)) }
    assert_empty @calls
  end

  test "le jour de l'échéance, la carte est débitée hors session et la mensualité est payée" do
    with_stripe(Intent.new(id: "pi_1", status: "succeeded")) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 16)) }

    params, opts = @calls.sole
    assert_equal 15_000, params[:amount]
    assert_equal "pm_card", params[:payment_method]
    assert params[:off_session]
    assert_equal "installment-#{@second.id}-debit-1", opts[:idempotency_key]
    assert @second.reload.paid?
    assert_equal "succeeded", @second.debit_status

    # Rejoué le même jour : rien ne repart.
    with_stripe(Intent.new(id: "pi_2", status: "succeeded")) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 16)) }
    assert_equal 1, @calls.size
  end

  test "un prélèvement SEPA reste en cours : aucun second essai tant que le webhook n'a pas conclu" do
    @plan.update!(stripe_payment_method_type: "sepa_debit", stripe_payment_method_id: "pm_sepa")
    with_stripe(Intent.new(id: "pi_s", status: "processing")) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 16)) }

    assert_nil @calls.sole.first[:off_session]
    assert_equal %w[sepa_debit], @calls.sole.first[:allowed_payment_method_types]
    assert_equal "sepa_debit", @second.reload.payment.payment_method
    assert_equal "processing", @second.reload.debit_status
    assert_not @second.paid?

    with_stripe(Intent.new(id: "pi_s2", status: "processing")) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 20)) }
    assert_equal 1, @calls.size
  end

  test "carte refusée : e-mail avec un lien, nouvel essai 3 jours plus tard, puis plus rien" do
    refused = Stripe::CardError.new("Ta carte a été refusée.", nil, code: "card_declined")
    assert_enqueued_emails 1 do
      with_stripe(raise_error: refused) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 16)) }
    end
    assert_equal "failed", @second.reload.debit_status
    assert_equal 1, @second.debit_attempts
    assert_match "refusée", @second.debit_failure_reason

    with_stripe(raise_error: refused) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 18)) }
    assert_equal 1, @calls.size, "pas de nouvel essai avant 3 jours"

    assert_enqueued_emails 1 do
      with_stripe(raise_error: refused) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 19)) }
    end
    assert_equal 2, @second.reload.debit_attempts

    with_stripe(raise_error: refused) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 25)) }
    assert_equal 2, @calls.size, "deux essais au plus"
    assert_equal "registered", @participant.reload.status, "la place n'est jamais retirée"
  end

  test "14 jours après l'échéance sans paiement, la coordination est alertée une seule fois" do
    refused = Stripe::CardError.new("Refusée", nil, code: "card_declined")
    with_stripe(raise_error: refused) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 16)) }
    with_stripe(raise_error: refused) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 19)) }

    assert_enqueued_emails 1 do
      with_stripe(raise_error: refused) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 30)) }
    end
    assert_not_nil @second.reload.coordination_alerted_at
    assert_no_enqueued_emails do
      with_stripe(raise_error: refused) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 31)) }
    end
  end

  test "une mensualité payée autrement (virement) n'est pas prélevée" do
    @second.mark_paid!
    with_stripe(Intent.new(id: "pi_1", status: "succeeded")) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 16)) }
    assert_empty @calls
  end

  test "une inscription annulée n'est jamais prélevée" do
    @participant.update!(status: "cancelled")
    with_stripe(Intent.new(id: "pi_1", status: "succeeded")) { Academio::InstallmentDebits.run(on: Date.new(2027, 1, 16)) }
    assert_empty @calls
  end

  test "dans le job quotidien : pas de relance J+3 en plus du second essai, puis la relance hebdomadaire reprend" do
    refused = Stripe::CardError.new("Refusée", nil, code: "card_declined")
    job = AcademyLifecycleEmailsJob.new
    kinds = -> { AcademyEmailDelivery.where(payment_installment: @second).order(:sent_at).pluck(:kind) }

    [ 16, 19 ].each do |day|
      travel_to(Time.zone.local(2027, 1, day, 9)) { with_stripe(raise_error: refused) { job.perform(on: Date.new(2027, 1, day)) } }
    end
    assert_equal %w[installment_debit_failed installment_overdue], kinds.call - %w[installment_upcoming]

    travel_to Time.zone.local(2027, 1, 26, 9) do
      with_stripe(raise_error: refused) { job.perform(on: Date.new(2027, 1, 26)) }
    end
    assert_includes kinds.call, "installment_weekly"
    assert_equal 2, @calls.size
  end
end
