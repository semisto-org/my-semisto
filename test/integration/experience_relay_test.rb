require "test_helper"
require "action_mailbox/test_helper"

# Semisto Experience (2026-10-08) — étape 4 : la messagerie relais. Un inscrit
# écrit à son adresse relais, le formateur reçoit sans voir son adresse ; le
# formateur répond (par email ou depuis My Semisto), l'inscrit reçoit sans voir
# celle du formateur. Tout autre expéditeur est refusé.
class ExperienceRelayTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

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
    contact = @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: "Julien@Example.com")
    trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
    agreement = @hub.experience_agreements.create!(body: "Art.")
    proposal = @hub.experience_proposals.new(experience_slot: slot, experience_trainer: trainer, title: "Greffer ses fruitiers",
                                             summary: "Une journée.", min_participants: 3, max_participants: 12, price_euros: "60",
                                             billing_name: "Julien", billing_number: "BE01")
    proposal.accept_agreement!(agreement)
    proposal.save!
    @activity = proposal.select!(by: @user)
    @participant = enroll("Lou", "lou@example.com")
    @relay = ExperienceRelay.for_participant(@participant)
  end

  teardown do
    travel_back
    MySemisto::AuthThrottle.reset!
  end

  def enroll(first_name, email, status: "registered")
    list = @activity.participant_list_root(creator: @user)
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Inscrite", email: email)
    Recording.compose!(bucket: @activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: status), title: contact.display_name).recordable
  end

  def receive(from:, body: "Bonjour, faut-il des gants ?", **headers)
    receive_inbound_email_from_mail(to: @relay.address, from: from, subject: "Question", body: body, **headers)
  end

  test "une inscription Experience a son adresse relais, une seule ; une autre session n'en a pas" do
    assert_match(/\Aexperience-[a-z0-9]{20}@in\.terranova\.semisto\.org\z/, @relay.address)
    assert_equal @relay, ExperienceRelay.for_participant(@participant)
    other = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    list = other.participant_list_root(creator: @user)
    p = Recording.compose!(bucket: other, creator: @user, parent: list,
                           recordable: Participant.new(contact: @participant.contact, status: "registered"), title: "x").recordable
    assert_nil ExperienceRelay.for_participant(p)
  end

  test "l'inscrit écrit : le formateur reçoit, sans l'adresse de l'inscrit, et répond au relais" do
    sent = capture_emails { receive(from: "Lou <lou@example.com>", body: "Faut-il des gants ?\n\nLe 3 oct., Julien via Semisto <x@y> a écrit :\n> vieux texte lou@example.com") }
    assert_equal 1, sent.size
    mail = sent.first
    assert_equal [ "julien@example.com" ], mail.to.map(&:downcase)
    assert_equal [ @relay.address ], mail.reply_to
    assert_includes mail[:from].to_s, "Lou Inscrite via Semisto"
    assert_includes mail.text_part.body.to_s, "Faut-il des gants ?"
    assert_no_match "lou@example.com", mail.encoded
    message = @relay.experience_messages.last
    assert_equal "to_trainer", message.direction
    assert_equal "Faut-il des gants ?", message.body
  end

  test "le formateur répond par email : l'inscrit reçoit, sans l'adresse du formateur" do
    sent = capture_emails { receive(from: "julien@example.com", body: "Oui, des gants de jardin.") }
    assert_equal [ "lou@example.com" ], sent.first.to
    assert_equal [ @relay.address ], sent.first.reply_to
    assert_no_match(/julien@example\.com/i, sent.first.encoded)
    assert_equal "to_participant", @relay.experience_messages.last.direction
  end

  test "un inconnu, une inscription annulée ou une réponse automatique ne passent pas" do
    assert_no_emails do
      inbound = receive(from: "spam@example.com")
      assert inbound.bounced?
      inbound = receive(from: "lou@example.com", "Auto-Submitted" => "auto-replied")
      assert_not inbound.bounced?
      inbound = receive_inbound_email_from_mail(to: "experience-inconnu00000000000@in.terranova.semisto.org", from: "lou@example.com", body: "x")
      assert inbound.bounced?
      @participant.update!(status: "cancelled")
      assert receive(from: "lou@example.com").bounced?
    end
    assert_equal 0, ExperienceMessage.count
  end

  test "au-delà de la limite du jour, le relais refuse (boucle ou abus)" do
    ExperienceRelay::DAILY_LIMIT.times { @relay.experience_messages.create!(hub: @hub, direction: "to_trainer", body: "x") }
    assert receive(from: "lou@example.com").bounced?
  end

  test "le formateur écrit depuis My Semisto et relit le fil ; un autre relais répond 404" do
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@member) }
    get "/my/experience/#{@activity.id}"
    assert_select "[data-testid=experience-registrant] a[href=?]", "/experience/#{@activity.id}/messages/#{@relay.id}"

    assert_enqueued_emails 1 do
      post "/my/experience/#{@activity.id}/messages/#{@relay.id}", params: { experience_message: { subject: "", body: "Bienvenue !" } }
    end
    assert_redirected_to "/my/experience/#{@activity.id}/messages/#{@relay.id}"
    receive(from: "lou@example.com", body: "Merci !")

    get "/my/experience/#{@activity.id}/messages/#{@relay.id}"
    assert_response :success
    assert_select "[data-testid=experience-message]", 2
    assert_select "[data-testid=experience-message][data-direction=to_trainer]", text: /Merci/
    assert_no_match "lou@example.com", response.body

    mail = ExperienceMailer.relay(@relay.experience_messages.find_by(direction: "to_participant"))
    assert_equal [ "lou@example.com" ], mail.to
    assert_includes mail.subject, "Greffer ses fruitiers"

    other_project = Project.create!(hub: @hub, name: "Autre", kind: "circle", creator: @user)
    list = other_project.participant_list_root(creator: @user)
    p = Recording.compose!(bucket: other_project, creator: @user, parent: list,
                           recordable: Participant.new(contact: @participant.contact, status: "registered"), title: "x").recordable
    foreign = ExperienceRelay.create!(hub: @hub, project: other_project, participant: p)
    get "/my/experience/#{@activity.id}/messages/#{foreign.id}"
    assert_response :not_found
  end

  test "la confirmation d'inscription donne l'adresse relais" do
    mail = AcademyMailer.registration_confirmation(@participant)
    assert_includes mail.text_part.body.to_s, @relay.address
    assert_includes mail.html_part.body.to_s, @relay.address
  end
end
