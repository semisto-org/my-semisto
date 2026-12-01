require "test_helper"
require "action_mailbox/test_helper"

# Semisto Experience (2026-10-12) — la coordination lit les fils relais dans
# Academio (pas de copie par email) et peut répondre à un inscrit à la place
# du formateur ; le formateur reçoit une copie cachée et retrouve la réponse
# dans son fil My Semisto.
class ExperienceCoordinationMessagesTest < ActionDispatch::IntegrationTest
  include ActionMailbox::TestHelper
  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    travel_to Time.zone.local(2026, 10, 8, 10)
    @user = users(:one)
    @hub = hubs(:wallonie)
    @member = Member.create!(email: "julien@example.com", name: "Julien Greffeur", locale: "fr")
    MemberEnrollment.create!(member: @member, hub: @hub, status: "active", joined_on: Date.current)
    type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    slot = @hub.experience_slots.create!(training_type: type, date: Date.new(2027, 3, 13), start_time: "09:30", end_time: "15:30")
    contact = @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: "julien@example.com")
    trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
    agreement = @hub.experience_agreements.create!(body: "Art.")
    proposal = @hub.experience_proposals.new(experience_slot: slot, experience_trainer: trainer, title: "Greffer ses fruitiers",
                                             summary: "Une journée.", min_participants: 3, max_participants: 12, price_euros: "60",
                                             billing_name: "Julien", billing_number: "BE01")
    proposal.accept_agreement!(agreement)
    proposal.save!
    @activity = proposal.select!(by: @user)
    list = @activity.participant_list_root(creator: @user)
    lou = @hub.contacts.create!(kind: "person", first_name: "Lou", last_name: "Inscrite", email: "lou@example.com")
    @participant = Recording.compose!(bucket: @activity, creator: @user, parent: list,
                                      recordable: Participant.new(contact: lou, status: "registered"), title: lou.display_name).recordable
    @relay = ExperienceRelay.for_participant(@participant)
    receive_inbound_email_from_mail(to: @relay.address, from: "lou@example.com", subject: "Question", body: "Faut-il des gants ?")
  end

  teardown do
    travel_back
    MySemisto::AuthThrottle.reset!
  end

  test "la coordination voit le fil dans Academio, marqué « À répondre »" do
    connecte!(@user)
    get academio_experience_conversations_path
    assert_response :success
    assert_select "[data-testid=experience-conversation-row]", 1
    assert_select "[data-testid=conversation-awaiting]", text: "À répondre"
    assert_includes response.body, "Faut-il des gants ?"

    get academio_experience_conversation_path(@relay)
    assert_response :success
    assert_select "[data-testid=experience-message][data-direction=to_trainer]", 1
    assert_no_match "lou@example.com", response.body
  end

  test "la coordination répond : l'inscrit reçoit au nom de la coordination, le formateur en copie cachée" do
    connecte!(@user)
    sent = capture_emails do
      perform_enqueued_jobs do
        post reply_academio_experience_conversation_path(@relay), params: { experience_message: { subject: "", body: "Oui, des gants de jardin." } }
      end
    end
    assert_redirected_to academio_experience_conversation_path(@relay)
    assert_equal 1, sent.size
    mail = sent.first
    assert_equal [ "lou@example.com" ], mail.to
    assert_equal [ "julien@example.com" ], mail.bcc
    assert_equal [ @relay.address ], mail.reply_to
    assert_includes mail[:from].to_s, "La coordination Semisto via Semisto"
    message = @relay.experience_messages.last
    assert_equal "to_participant", message.direction
    assert_equal @user, message.author
    assert message.by_coordination?

    # Le formateur la retrouve dans son fil My Semisto.
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@member) }
    get "/my/experience/#{@activity.id}/messages/#{@relay.id}"
    assert_response :success
    assert_includes response.body, "Coordination Semisto"
    assert_includes response.body, "Oui, des gants de jardin."
  end

  test "un fil fermé (inscription annulée) ne reçoit plus de réponse" do
    @participant.update!(status: "cancelled")
    connecte!(@user)
    assert_no_difference -> { ExperienceMessage.count } do
      post reply_academio_experience_conversation_path(@relay), params: { experience_message: { body: "Bonjour" } }
    end
    assert_redirected_to academio_experience_conversation_path(@relay)
  end

  test "le fil d'un autre hub est introuvable" do
    other = hubs(:catalunya)
    @relay.update_columns(hub_id: other.id)
    connecte!(@user)
    get academio_experience_conversation_path(@relay)
    assert_response :not_found
  end

  def connecte!(user)
    InterfaceGrant.find_or_create_by!(user: user, interface: "academio", hub: @hub)
    sign_in_as user
    post switch_hub_path(@hub)
  end
end
