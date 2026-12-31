require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# « Créer le contact » and « Qui m'écrit » (Michael, 2026-12-23).
class MailContactsTest < ActionDispatch::IntegrationTest
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  SIGNED = "Bonjour,\n\nOn aimerait planter.\n\nBelle journée,\nHélène Marchal\nÉcole des Tilleuls\n5000 Namur\n0470 12 34 56"

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    Membership.find_or_create_by!(user: @me, hub: @hub) { |m| m.role = "member" }
    grant_mail(@me)
    grant "contacto"
    @mailbox = create_mailbox
    @conversation = arrived("helene@exemple.org", "Hélène Marchal", SIGNED)
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def grant(interface) = InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: interface) { |g| g.granted_by = @me }
  def revoke(interface) = InterfaceGrant.where(user: @me, hub: @hub, interface: interface).destroy_all

  def arrived(email, name, text, mailbox: @mailbox, outgoing: false, at: Time.current)
    @gmail_id = @gmail_id.to_i + 1
    conversation = mailbox.conversations.create!(gmail_thread_id: "t#{@gmail_id}", subject: "Plantation #{@gmail_id}", status: "to_handle", last_message_at: at,
                                                 correspondent_email: email, correspondent_name: name)
    conversation.messages.create!(mailbox: mailbox, gmail_id: "m#{@gmail_id}", from_email: email, from_name: name, body_text: text, sent_at: at, outgoing: outgoing)
    conversation
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")
  def write(path, **params) = post("/api/v1/mail#{path}", params: params, headers: ORIGIN, as: :json)
  def person(first, last, email = nil, hub: @hub) = hub.contacts.create!(kind: "person", first_name: first, last_name: last, email: email)

  def strangers(conversation = @conversation)
    get "/api/v1/mail/conversations/#{conversation.id}"
    json["strangers"]
  end

  def who(email = "helene@exemple.org")
    get "/api/v1/mail/correspondent", params: { email: email }
    assert_response :success
    json["correspondent"]
  end

  test "a stranger may be added; a contact, the team and a machine may not" do
    assert_equal [ "helene@exemple.org" ], strangers
    person("Hélène", "Marchal", "Helene@exemple.org")
    assert_equal [], strangers
    assert_equal [], strangers(arrived(@me.email_address, "Moi", "x"))
    assert_equal [], strangers(arrived("no-reply@exemple.org", "Robot", "x"))
    assert_equal [], strangers(arrived(@mailbox.email_address, "Wallonie", "x"))
    person("Paul", "Ailleurs", "paul@exemple.org", hub: hubs(:catalunya))
    assert_equal [ "paul@exemple.org" ], strangers(arrived("paul@exemple.org", "Paul", "x"))
  end

  test "without the Contacts lens, no card is shown nor written" do
    person("Hélène", "Marchal", "helene@exemple.org")
    revoke "contacto"
    assert_equal [], strangers(arrived("paul@exemple.org", "Paul", "x"))
    assert_equal [ nil, false, nil ], who.values_at("contact", "can_create", "projects")
    get "/api/v1/mail/messages/#{@conversation.messages.first.id}/contact-draft"
    assert_response :forbidden
    assert_no_difference("Contact.count") { write "/contacts", first_name: "Paul", email: "paul@exemple.org" }
    assert_response :forbidden
  end

  test "without the Mail lens, nothing opens" do
    revoke "mail"
    get "/api/v1/mail/correspondent", params: { email: "helene@exemple.org" }
    assert_response :forbidden
  end

  test "the draft reads the signature and names the likely cards" do
    twin = person("Marchal", "Helene", "h.marchal@exemple.org")
    person("Hélène", "Durand")
    person("Hélène", "Marchal", hub: hubs(:catalunya))
    get "/api/v1/mail/messages/#{@conversation.messages.first.id}/contact-draft"
    assert_response :success
    assert_equal({ "email" => "helene@exemple.org", "first_name" => "Hélène", "last_name" => "Marchal", "organisation" => "École des Tilleuls", "phone" => "0470 12 34 56",
                   "city" => "Namur", "likely" => [ { "id" => twin.id, "name" => "Marchal Helene", "email" => "h.marchal@exemple.org" } ] }, json["contact_draft"])
  end

  test "creating the person finds their organisation, or creates it" do
    school = @hub.contacts.create!(kind: "organisation", organisation_name: "Ecole des tilleuls")
    write "/contacts", first_name: "Hélène", last_name: "Marchal", email: "Helene@exemple.org", organisation: "École des Tilleuls", phone: "0470 12 34 56", city: "Namur"
    assert_response :created
    helene = @hub.contacts.find(json.dig("contact", "id"))
    assert_equal [ school ], helene.linked_organisations.to_a
    assert_equal [ "0470 12 34 56", "Namur" ], [ helene.phone, helene.city ]
    assert_equal [], strangers

    write "/contacts", first_name: "Paul", email: "paul@exemple.org", organisation: "Ferme du Verger"
    assert_equal [ "Ferme du Verger" ], @hub.contacts.find(json.dig("contact", "id")).linked_organisations.pluck(:organisation_name)
  end

  test "without a name, the card is the organisation's" do
    write "/contacts", organisation: "Commune de Beauval", email: "info@exemple.org"
    town = @hub.contacts.find(json.dig("contact", "id"))
    assert town.organisation?
    write "/contacts", organisation: "commune de beauval", email: "travaux@exemple.org"
    assert_equal town.id, json.dig("contact", "id")
    assert_equal [ "travaux@exemple.org" ], town.other_emails.pluck(:email)
    assert_equal "Commune de Beauval", who("travaux@exemple.org").dig("contact", "name")
  end

  test "what is refused says why, and leaves nothing behind" do
    person("Hélène", "Marchal", "helene@exemple.org")
    assert_no_difference "Contact.count" do
      write "/contacts", email: "x@exemple.org"
      assert_equal "name_missing", code
      write "/contacts", first_name: "Paul", email: "paul"
      assert_equal "invalid_email", code
      write "/contacts", first_name: "Autre", email: "helene@exemple.org", organisation: "Ferme neuve"
      assert_equal "email_taken", code
    end
  end

  test "an address joins the card that looks like them" do
    helene = person("Hélène", "Marchal", "h.marchal@exemple.org")
    write "/contacts/#{helene.id}/emails", email: "Helene@exemple.org"
    assert_response :success
    assert_equal [ "h.marchal@exemple.org", "helene@exemple.org" ], who.dig("contact", "emails")
    assert_equal helene, Contact.person_by_email(@hub, "helene@exemple.org")
    assert_includes @hub.contacts.search_query("helene@ex"), helene
    write "/contacts/#{helene.id}/emails", email: "helene@exemple.org"
    assert_equal "email_taken", code

    blank = person("Paul", "Durand")
    write "/contacts/#{blank.id}/emails", email: "paul@exemple.org"
    assert_equal "paul@exemple.org", blank.reload.email
    write "/contacts/#{person('A', 'B', hub: hubs(:catalunya)).id}/emails", email: "z@exemple.org"
    assert_response :not_found
  end

  test "the card shows its other addresses, and one may be removed" do
    helene = person("Hélène", "Marchal", "h.marchal@exemple.org")
    other = helene.other_emails.create!(email: "helene@exemple.org")
    get "/api/v1/my/contacts/#{helene.id}"
    assert_equal [ { "id" => other.id, "email" => "helene@exemple.org" } ], json.dig("contacts_record", "contact", "other_emails")
    delete "/api/v1/my/contacts/#{helene.id}/emails/#{other.id}", headers: ORIGIN
    assert_response :no_content
    assert_empty helene.other_emails.reload
  end

  test "a merge keeps every address" do
    kept = person("Hélène", "Marchal", "h.marchal@exemple.org")
    lost = person("Helene", "Marchal", "perdue@exemple.org")
    lost.other_emails.create!(email: "helene@exemple.org")
    kept.merge_into!(lost, actor: @me)
    assert_equal [ "helene@exemple.org" ], kept.other_emails.reload.pluck(:email)
  end

  test "who writes: their card, their registrations and what was written before" do
    helene = person("Hélène", "Marchal", "h.marchal@exemple.org")
    helene.other_emails.create!(email: "helene@exemple.org")
    before = arrived("h.marchal@exemple.org", "Hélène", "Avant", at: 3.days.ago)
    answer = who
    assert_equal "Hélène Marchal", answer.dig("contact", "name")
    assert_nil answer["registrations"]
    assert_equal [ 2, [ @conversation.id, before.id ] ], [ answer.dig("exchanges", "total"), answer.dig("exchanges", "latest").pluck("id") ]
    get "/api/v1/mail/correspondent", params: { email: "helene@exemple.org", except: @conversation.id }
    assert_equal 1, json.dig("correspondent", "exchanges", "total")
    grant "academio"
    assert_equal [], who["registrations"]
    session = Project.create!(hub: @hub, name: "Tailler un fruitier", kind: "academy", creator: @me, access: "all_access", status: "active")
    Recording.compose!(bucket: session, creator: @me, parent: session.training_root, title: "Hélène",
                       recordable: Participant.new(contact: helene, status: "registered", source: "manual"))
    assert_equal [ [ "Tailler un fruitier", 0 ] ], who["registrations"].map { |r| r.values_at("name", "due_cents") }
  end

  test "the projects are those one may open" do
    helene = person("Hélène", "Marchal", "helene@exemple.org")
    seen, hidden = [ @me, users(:two) ].map { |u| @hub.projects.create!(name: "Jardin #{u.id}", creator: u, kind: "design", access: "invite_only") }
    seen.project_memberships.find_or_create_by!(user: @me)
    hidden.project_memberships.where(user: @me).destroy_all
    Membership.find_or_create_by!(user: users(:two), hub: @hub) { |m| m.role = "admin" }.update!(role: "admin")
    Membership.find_by!(user: @me, hub: @hub).update!(role: "member")
    [ seen, hidden ].each { |p| ProjectHolder.create!(project: p, contact: helene, primary: true) }
    assert_equal [ seen.id ], who["projects"].pluck("id")
  end
end
