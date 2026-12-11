require "test_helper"

class PaymentsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Formation taille", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    list = @project.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @project.install_tool!(kind: "reporting", name: "Reporting", creator: @user)
    contact = @hub.contacts.create!(kind: "person", first_name: "Sami", email: "sami@example.com")
    @participant_rec = Recording.compose!(bucket: @project, creator: @user, parent: list,
                                          recordable: Participant.new(contact: contact, status: "registered"), title: "Sami")
  end

  test "record a payment for a participant and see revenue in academy reporting" do
    assert_difference -> { Payment.count }, 1 do
      post payments_path(participant_recording_id: @participant_rec.id), params: { payment: { amount_euros: "120", status: "paid", kind: "full" } }
    end
    assert_equal 12000, @participant_rec.recordable.paid_cents

    get project_reporting_path(@project, ancienne: 1)
    assert_response :success
    assert_match "recettes encaissées", response.body
    assert_match "120", response.body
  end

  test "Encaisser en attente : sous le verrou du participant, un second lien est refusé" do
    requetes = []
    abonnement = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, charge| requetes << charge[:sql] }
    post payments_path(participant_recording_id: @participant_rec.id), params: { payment: { amount_euros: "50", status: "pending", kind: "full" } }
    ActiveSupport::Notifications.unsubscribe(abonnement)

    verrou = requetes.index { |q| q.match?(/FROM "participants".*FOR UPDATE/m) }
    insertion = requetes.index { |q| q.start_with?('INSERT INTO "payments"') }
    assert verrou, "le participant doit être verrouillé"
    assert insertion && verrou < insertion, "le verrou précède la création du lien"

    assert_no_difference -> { Payment.count } do
      post payments_path(participant_recording_id: @participant_rec.id), params: { payment: { amount_euros: "50", status: "pending", kind: "full" } }
    end
    assert_equal I18n.t("academio.payments.errors.pending_payment_exists"), flash[:alert]
  end
end
