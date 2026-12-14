require "test_helper"

# Paylink — depuis l'admin (édition d'une inscription) : créer un paiement en attente,
# afficher/copier son lien de paiement, et l'envoyer par e-mail au contact.
class ParticipantsPaylinkTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @activity = Project.create!(hub: @hub, name: "Formation taille", kind: "academy", creator: @user)
    @activity.project_memberships.create!(user: @user)
    @list = @activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: ParticipantCategory.new(label: "Adulte", price_cents: 12000)).recordable
    contact = @hub.contacts.create!(kind: "person", first_name: "Alice", email: "alice@example.com")
    @recording = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
      recordable: Participant.new(contact: contact, participant_category: @cat, status: "registered", source: "manual"),
      title: "Alice")
    @participant = @recording.recordable
  end

  test "create_payment crée un Payment en attente pour le dû restant" do
    assert_difference -> { Payment.count }, 1 do
      post create_payment_participant_path(@recording)
    end
    payment = @participant.payments.last
    assert_equal 12000, payment.amount_cents
    assert_equal "pending", payment.status
    assert payment.pay_token.present?
    assert_redirected_to edit_participant_path(@recording)
  end

  test "create_payment sans montant dû → refus, aucun paiement" do
    @participant.payments.create!(amount_cents: 12000, status: "paid") # déjà à jour
    assert_no_difference -> { Payment.count } do
      post create_payment_participant_path(@recording)
    end
    assert_redirected_to edit_participant_path(@recording)
    assert_equal I18n.t("flash.participants.nothing_due"), flash[:alert]
  end

  test "la page d'édition affiche le lien de paiement copiable quand un paiement est en attente" do
    payment = @participant.payments.create!(amount_cents: 12000, status: "pending")
    get edit_participant_path(@recording, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=paylink-url][value=?]", public_payment_url(payment.pay_token)
    assert_select "[data-testid=paylink-send]"
  end

  test "send_payment_link envoie l'e-mail de lien de paiement au contact" do
    payment = @participant.payments.create!(amount_cents: 12000, status: "pending")
    assert_enqueued_email_with AcademyMailer, :payment_link, args: [ payment ] do
      post send_payment_link_participant_path(@recording)
    end
    assert_redirected_to edit_participant_path(@recording)
  end

  test "send_payment_link sans paiement en attente → refus explicite" do
    post send_payment_link_participant_path(@recording)
    assert_redirected_to edit_participant_path(@recording)
    assert_equal I18n.t("flash.participants.no_pending_payment"), flash[:alert]
  end
end
