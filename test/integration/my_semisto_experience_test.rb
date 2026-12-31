require "test_helper"

# Semisto Experience (2026-10-08) — étape 3 : l'espace du formateur dans
# My Semisto. Il voit ses sessions retenues et ses propositions, les NOMS de
# ses inscrits (jamais leurs coordonnées), et écrit à tous avec copie à
# formations@. Une session qui n'est pas la sienne répond 404.
class MySemistoExperienceTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  include ActionMailer::TestHelper

  setup do
    MySemisto::AuthThrottle.reset!
    travel_to Time.zone.local(2026, 10, 8, 10)
    @user = users(:one)
    @hub = hubs(:wallonie)
    @member = Member.create!(email: "julien@example.com", name: "Julien Greffeur", locale: "fr")
    MemberEnrollment.create!(member: @member, hub: @hub, status: "active", joined_on: Date.current)
    type = @hub.training_types.create!(name: "Semisto Experience", experience: true)
    @slot = @hub.experience_slots.create!(training_type: type, date: Date.new(2027, 3, 13), start_time: "09:30", end_time: "15:30")
    contact = @hub.contacts.create!(kind: "person", first_name: "Julien", last_name: "Greffeur", email: "julien@example.com")
    @trainer = ExperienceTrainer.for_contact!(hub: @hub, contact: contact)
    agreement = @hub.experience_agreements.create!(body: "Art.")
    @proposal = @hub.experience_proposals.new(experience_slot: @slot, experience_trainer: @trainer, title: "Greffer ses fruitiers",
                                              summary: "Une journée.", min_participants: 3, max_participants: 12, price_euros: "60",
                                              billing_name: "Julien", billing_number: "BE01")
    @proposal.accept_agreement!(agreement)
    @proposal.save!
    @activity = @proposal.select!(by: @user)
  end

  teardown do
    travel_back
    MySemisto::AuthThrottle.reset!
  end

  def sign_in_portal(member = @member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def enroll(first_name, email, status: "registered")
    list = @activity.participant_list_root(creator: @user)
    contact = @hub.contacts.create!(kind: "person", first_name: first_name, last_name: "Inscrite", email: email, phone: "+32470000000")
    Recording.compose!(bucket: @activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: status), title: contact.display_name)
  end

  test "le formateur trouve son espace dans le menu, ses sessions et son lien de proposition" do
    sign_in_portal
    get "/my/experience"
    assert_response :success
    assert_select "a[href='/experience']"
    assert_select "[data-testid=experience-session-card]", 1
    assert_select "[data-testid=experience-session-count]", text: /0 inscrit/
    assert_select "[data-testid=experience-propose] a[href=?]", "http://example.com/experience/#{@trainer.token}"
  end

  test "un membre qui n'est pas formateur n'a ni l'entrée de menu ni l'espace" do
    other = Member.create!(email: "anne@example.com", name: "Anne", locale: "fr")
    MemberEnrollment.create!(member: other, hub: @hub, status: "active", joined_on: Date.current)
    sign_in_portal(other)
    get "/my/academy"
    assert_select "a[href='/experience']", 0
    get "/my/experience"
    assert_response :not_found
    get "/my/experience/#{@activity.id}"
    assert_response :not_found
  end

  test "la session montre les noms des inscrits, jamais leurs coordonnées, et la jauge" do
    enroll("Lou", "lou@example.com")
    enroll("Max", "max@example.com", status: "cancelled")
    sign_in_portal
    get "/my/experience/#{@activity.id}"
    assert_response :success
    assert_select "[data-testid=experience-registrant]", 1
    assert_select "[data-testid=experience-registrant]", text: /Lou/
    assert_no_match "lou@example.com", response.body
    assert_no_match "+32470000000", response.body
    assert_select "[data-testid=experience-below-min]"
    assert_select "[data-testid=experience-documents] a[href=?]", "/trainer/#{@activity.id}"

    # Formateur de l'activité : ses documents vivent dans l'Espace formateur.
    get "/my/trainer/#{@activity.id}"
    assert_response :success
  end

  test "l'email groupé part à chaque inscrit par son relais, avec copie à formations@" do
    enroll("Lou", "lou@example.com")
    enroll("Zoé", "zoe@example.com", status: "confirmed")
    enroll("Wait", "wait@example.com", status: "waitlist")
    sign_in_portal

    assert_enqueued_emails 3 do
      post "/my/experience/#{@activity.id}/email", params: { experience_broadcast: { subject: "Infos pratiques", body: "Prévoyez des bottes." } }
    end
    assert_redirected_to "/my/experience/#{@activity.id}"
    broadcast = @activity.experience_broadcasts.last
    assert_equal 2, broadcast.recipients_count

    relay = @activity.experience_relays.detect { |r| r.participant_email == "lou@example.com" }
    mail = ExperienceMailer.broadcast(broadcast, relay)
    assert_equal [ "lou@example.com" ], mail.to
    assert_equal [ relay.address ], mail.reply_to
    assert_includes mail[:from].to_s, "Julien GREFFEUR via Semisto"
    assert_includes mail.subject, "Infos pratiques"
    assert_includes mail.text_part.body.to_s, "Prévoyez des bottes."

    copy = ExperienceMailer.broadcast(broadcast)
    assert_equal [ ExperienceMailer::ACADEMY_INBOX ], copy.to

    get "/my/experience/#{@activity.id}"
    assert_select "[data-testid=email-history] li", 1
  end

  test "sans inscrit, rien ne part ; sans objet, l'email est refusé" do
    sign_in_portal
    assert_no_enqueued_emails do
      post "/my/experience/#{@activity.id}/email", params: { experience_broadcast: { subject: "Bonjour", body: "Test" } }
    end
    enroll("Lou", "lou@example.com")
    assert_no_enqueued_emails do
      post "/my/experience/#{@activity.id}/email", params: { experience_broadcast: { subject: "", body: "Test" } }
    end
    assert_response :unprocessable_entity
  end

  test "un formateur ne voit pas la session d'un autre formateur" do
    other_contact = @hub.contacts.create!(kind: "person", first_name: "Anne", email: "anne@example.com")
    ExperienceTrainer.for_contact!(hub: @hub, contact: other_contact)
    anne = Member.create!(email: "anne@example.com", name: "Anne", locale: "fr")
    MemberEnrollment.create!(member: anne, hub: @hub, status: "active", joined_on: Date.current)
    sign_in_portal(anne)
    get "/my/experience"
    assert_response :success
    assert_select "[data-testid=experience-session-card]", 0
    get "/my/experience/#{@activity.id}"
    assert_response :not_found
    post "/my/experience/#{@activity.id}/email", params: { experience_broadcast: { subject: "x", body: "y" } }
    assert_response :not_found
  end
end
