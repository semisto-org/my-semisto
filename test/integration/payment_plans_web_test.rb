require "test_helper"

class PaymentPlansWebTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Formation taille", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    list = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Ben", email: "ben@example.com")
    @participant_rec = Recording.compose!(bucket: @project, creator: @user, parent: list,
                                          recordable: Participant.new(contact: contact, status: "registered"), title: "Ben")
  end

  test "define an acompte + solde payment plan for a participant" do
    assert_difference -> { PaymentInstallment.count }, 2 do
      post payment_plans_path(participant_recording_id: @participant_rec.id),
           params: { payment_plan: { deposit_euros: "50", deposit_due_on: "2026-07-01", balance_euros: "70", balance_due_on: "2026-09-01" } }
    end
    plan = @participant_rec.recordable.reload.payment_plan
    assert_equal 12000, plan.total_cents
    assert_equal 12000, plan.outstanding_cents # nothing paid yet
    assert_equal %w[Acompte Solde], plan.payment_installments.order(:id).map(&:label)
  end

  test "échéancier en plusieurs fois : poser, cocher, envoyer, retirer" do
    post payment_plans_path(participant_recording_id: @participant_rec.id),
         params: { payment_plan: { installments: {
           "0" => { amount_euros: "120", due_on: "2026-10-20", label: "" },
           "1" => { amount_euros: "400", due_on: "2026-12-05", label: "" },
           "2" => { amount_euros: "200", due_on: "2027-02-05", label: "Février" },
           "3" => { amount_euros: "", due_on: "", label: "" } } } }
    plan = @participant_rec.recordable.reload.payment_plan
    assert_equal [ "Acompte", "Échéance 2", "Février" ], plan.payment_installments.map(&:label)

    first = plan.payment_installments.first
    post mark_paid_payment_installment_path(first)
    assert first.reload.payment.paid?

    get participant_list_path(@participant_rec.parent)
    assert_response :success
    assert_select "[data-testid=plan-installment][data-state=paid]", 1
    assert_select "[data-testid=installment-unmark-paid]", 1

    assert_enqueued_email_with AcademyMailer, :payment_plan, args: [ plan ] do
      post deliver_payment_plans_path(participant_recording_id: @participant_rec.id)
    end
    assert AcademyEmailDelivery.exists?(participant: plan.participant, kind: "payment_plan", manual: true)

    delete remove_payment_plans_path(participant_recording_id: @participant_rec.id)
    assert_nil @participant_rec.recordable.reload.payment_plan
    assert_equal [ "paid" ], @participant_rec.recordable.payments.pluck(:status)
  end

  test "un échéancier sans montant est refusé, avec un message" do
    post payment_plans_path(participant_recording_id: @participant_rec.id),
         params: { payment_plan: { installments: { "0" => { amount_euros: "", due_on: "" } } } }
    assert_nil @participant_rec.recordable.reload.payment_plan
    assert_equal I18n.t("echeancier.errors.empty"), flash[:alert]
  end
end
