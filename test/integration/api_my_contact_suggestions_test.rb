require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# « À compléter » (Michael, 2026-12-30): the people and their organisation first,
# from the domains, the registrations and the SHARED mailboxes. Nothing is
# written on a card before somebody says yes.
class ApiMyContactSuggestionsTest < ActionDispatch::IntegrationTest
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  SIGNED = "Bonjour,\n\nOn aimerait planter.\n\nBelle journée,\nHélène Marchal\nÉcole des Tilleuls\n5000 Namur\n0470 12 34 56"

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    grant "contacto"
    grant "mail"
    @mailbox = create_mailbox
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def grant(interface) = InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: interface) { |g| g.granted_by = @me }
  def person(first, last, email = nil, **more) = @hub.contacts.create!(kind: "person", first_name: first, last_name: last, email: email, **more)
  def organisation(name, email = nil) = @hub.contacts.create!(kind: "organisation", organisation_name: name, email: email)

  def arrived(email, name, text, mailbox: @mailbox, answered: false, **more)
    n = @n = @n.to_i + 1
    thread = mailbox.conversations.create!(gmail_thread_id: "t#{n}", subject: "Sujet #{n}", status: "to_handle", last_message_at: Time.current, last_inbound_at: Time.current,
                                           last_outbound_at: (Time.current if answered), correspondent_email: email, correspondent_name: name, **more)
    thread.messages.create!(mailbox: mailbox, gmail_id: "m#{n}", from_email: email, from_name: name, body_text: text, sent_at: Time.current, outgoing: false)
  end

  def json = JSON.parse(response.body)
  def write(gesture, **params) = post("/api/v1/my/contacts/suggestions/#{gesture}", params: params, headers: ORIGIN, as: :json)

  def rows(kind = nil, contact: nil)
    write "refresh"
    assert_response :success
    json["contact_suggestions"]["rows"].select { |r| (kind.nil? || r["kind"] == kind) && (contact.nil? || r.dig("contact", "id") == contact.id) }
  end

  test "a person goes to the organisation that has the domain of their address" do
    school = organisation("École Exemple", "info@ecole.exemple.org")
    lea = person("Léa", "Durand", "lea@ecole.exemple.org")
    row = rows("organisation", contact: lea).sole
    assert_equal [ school.id, "domain", "ecole.exemple.org" ], [ row.dig("organisation", "id"), row["source"], row["evidence"] ]
    assert_empty lea.linked_organisations, "nothing is written before a yes"

    write "accept", items: [ { id: row["id"] } ]
    assert_equal({ "accepted" => 1, "refused" => [] }, json)
    assert_equal [ school ], lea.reload.linked_organisations.to_a
    assert_empty rows("organisation", contact: lea)
  end

  test "a colleague already linked shows the way; two organisations for a domain, no guess" do
    farm = organisation("Ferme Exemple")
    ContactLink.create!(person: person("Paul", "Petit", "paul@ferme.exemple.org"), organisation: farm)
    lea = person("Léa", "Durand", "lea@ferme.exemple.org")
    assert_equal farm.id, rows("organisation", contact: lea).sole.dig("organisation", "id")

    organisation("Un", "un@double.exemple.org")
    organisation("Deux", "deux@double.exemple.org")
    zoe = person("Zoé", "Lambert", "zoe@double.exemple.org")
    row = rows("organisation", contact: zoe).sole
    assert_nil row["organisation"]
    assert_equal "", row.dig("details", "name")
    write "accept", items: [ { id: row["id"] } ]
    assert_equal "organisation_name_missing", json["refused"].sole["reason"]
    write "accept", items: [ { id: row["id"], details: { name: "deux" } } ]
    assert_equal [ "Deux" ], zoe.reload.linked_organisations.map(&:organisation_name)
  end

  test "a public address or a family domain names no organisation" do
    [ person("Léa", "Durand", "lea@gmail.com"), person("Marc", "Exemplaire", "marc@exemplaire.test"), person("Sans", "Adresse") ] # garde-donnees: ok, fictional
      .each { |p| assert_empty rows("organisation", contact: p) }
  end

  test "a signature gives the organisation, the phone and the town" do
    helene = person("Hélène", "Marchal", "helene@gmail.com") # garde-donnees: ok, fictional
    arrived("helene@gmail.com", "Hélène Marchal", SIGNED) # garde-donnees: ok, fictional
    found = rows(contact: helene).index_by { _1["kind"] }
    assert_equal %w[organisation phone place], found.keys.sort
    assert_equal "Wallonie", found["phone"]["evidence"]

    write "accept", items: found.values.map { { id: _1["id"] } }
    assert_equal 3, json["accepted"]
    helene.reload
    assert_equal [ "0470 12 34 56", "Namur", [ "École des Tilleuls" ] ], [ helene.phone, helene.city, helene.linked_organisations.map(&:organisation_name) ]
  end

  test "a card named by its address gets a name" do
    card = person("helene@exemple.org", nil, "helene@exemple.org")
    arrived("helene@exemple.org", "Hélène Marchal", "Bonjour")
    write "accept", items: [ { id: rows("name", contact: card).sole["id"] } ]
    assert_equal [ "Hélène", "Marchal" ], card.reload.values_at(:first_name, :last_name)
  end

  test "a newcomer is somebody we answered, never a newsletter, a machine nor the team" do
    arrived("helene@exemple.test", "Hélène Marchal", SIGNED, answered: true)
    arrived("jamais@exemple.test", "Sans Réponse", "x")
    arrived("no-reply@exemple.test", "Robot", "x", answered: true)
    arrived(@me.email_address, "Moi", "x", answered: true)
    row = rows("new_contact").sole
    assert_equal "helene@exemple.test", row["details"]["email"]

    assert_difference("Contact.count", 2) { write "accept", items: [ { id: row["id"] } ] }
    card = Contact.person_by_email(@hub, "helene@exemple.test")
    assert_equal [ "Hélène", [ "École des Tilleuls" ] ], [ card.first_name, card.linked_organisations.map(&:organisation_name) ]
  end

  test "somebody who has a card under another address gets the address, not a second card" do
    helene = person("Hélène", "Marchal", "helene@exemple.test")
    arrived("h.marchal@ecole.exemple.test", "MARCHAL Hélène", "Bonjour", answered: true)
    assert_empty rows("new_contact")
    assert_no_difference("Contact.count") { write "accept", items: [ { id: rows("email", contact: helene).sole["id"] } ] }
    assert_equal helene, Contact.person_by_email(@hub, "h.marchal@ecole.exemple.test")
    assert_empty rows("email")
  end

  test "a newcomer takes the organisation of their domain, and every field can be corrected" do
    organisation("École Exemple", "info@ecole.exemple.test")
    arrived("paul@ecole.exemple.test", "Paul Durand", "Bonjour", answered: true)
    details = rows("new_contact").sole["details"]
    assert_equal "École Exemple", details["organisation"]
    assert_equal %w[city email first_name last_name organisation phone], details.keys.sort
  end

  test "the team is no organisation to find" do
    own = ContactCompletion.domain_of(@mailbox.email_address)
    lea = person("Léa", "Durand", "lea@#{own}")
    arrived("zoe@#{own}", "Zoé Lambert", "Bonjour", answered: true)
    assert_empty rows("organisation", contact: lea)
    assert_empty rows("new_contact")
  end

  test "one's own mailbox is read when its owner asks, and what it says is theirs alone" do
    helene = person("Hélène", "Marchal", "helene@exemple.test")
    write "refresh", own_mailbox: true
    assert_equal "no_own_mailbox", json.dig("error", "code") || json["code"] || json["error"]

    mine = create_mailbox("moi@exemple.org", owner: @me)
    arrived("helene@exemple.test", "Hélène Marchal", SIGNED, mailbox: mine)
    arrived("paul@exemple.test", "Paul Petit", "Bonjour", mailbox: mine, answered: true)
    write "refresh", own_mailbox: true
    list = json["contact_suggestions"]
    assert_equal "moi@exemple.org", list["own_mailbox"]
    own = list["rows"].select { _1["own"] }
    assert_equal %w[new_contact organisation phone place], own.map { _1["kind"] }.sort
    assert_equal own.size, rows.count { _1["own"] }, "looking again in the shared ones leaves them"
    ContactCompletionJob.perform_now
    assert_equal own.size, ContactSuggestion.where(mailbox: mine).count

    # A colleague with the same lenses sees and decides nothing of it.
    other = users(:two)
    %w[contacto mail].each { |i| InterfaceGrant.find_or_create_by!(user: other, hub: @hub, interface: i) { |g| g.granted_by = @me } }
    sign_in_as other
    post switch_hub_path(@hub)
    get "/api/v1/my/contacts/suggestions"
    assert_empty json["contact_suggestions"]["rows"].select { _1["own"] }
    assert_nil json["contact_suggestions"]["own_mailbox"]
    write "accept", items: own.map { { id: _1["id"] } }
    assert_equal 0, json["accepted"]

    sign_in_as @me
    post switch_hub_path(@hub)
    write "accept", items: own.map { { id: _1["id"] } }
    assert_equal 4, json["accepted"]
    assert_equal "Namur", helene.reload.city
    assert_difference("ContactSuggestion.count", -4) { mine.destroy! }
  end

  test "what the shared mailboxes already say is not proposed twice" do
    helene = person("Hélène", "Marchal", "helene@exemple.test")
    arrived("helene@exemple.test", "Hélène Marchal", SIGNED)
    arrived("helene@exemple.test", "Hélène Marchal", SIGNED, mailbox: create_mailbox("moi@exemple.org", owner: @me))
    write "refresh", own_mailbox: true
    assert_equal [ false ], json["contact_suggestions"]["rows"].select { _1.dig("contact", "id") == helene.id }.map { _1["own"] }.uniq
  end

  test "a personal mailbox is never read by itself, and an email stays with the Mail space" do
    helene = person("Hélène", "Marchal", "helene@exemple.test")
    arrived("helene@exemple.test", "Hélène Marchal", SIGNED, mailbox: create_mailbox("moi@exemple.org", owner: @me))
    assert_empty rows("phone", contact: helene)

    arrived("helene@exemple.test", "Hélène Marchal", SIGNED)
    row = rows("phone", contact: helene).sole
    InterfaceGrant.where(user: @me, hub: @hub, interface: "mail").destroy_all
    assert_empty rows("phone", contact: helene)
    write "accept", items: [ { id: row["id"] } ]
    assert_equal 0, json["accepted"]
    write "dismiss", ids: [ row["id"] ]
    assert_equal 0, json["dismissed"]
  end

  test "a registration gives the town, and never replaces the one of the card" do
    lea = person("Léa", "Durand")
    Participant.create!(contact: lea, departure_city: "Huy", departure_postal_code: "4500", departure_country: "Belgique")
    row = rows("place", contact: lea).sole
    assert_equal({ "city" => "Huy", "postal_code" => "4500", "country" => "BE" }, row["details"])
    lea.update!(city: "Namur")
    write "accept", items: [ { id: row["id"] } ]
    assert_equal [ "Namur", "" ], lea.reload.values_at(:city, :postal_code)
  end

  test "a town written where the postal code goes is put back" do
    lea = person("Léa", "Durand")
    Participant.create!(contact: lea, departure_city: "4500", departure_postal_code: "Huy", departure_country: "Belgique")
    assert_equal({ "city" => "Huy", "postal_code" => "4500", "country" => "BE" }, rows("place", contact: lea).sole["details"])
  end

  test "what was set aside never comes back" do
    organisation("École Exemple", "info@ecole.exemple.org")
    lea = person("Léa", "Durand", "lea@ecole.exemple.org")
    write "dismiss", ids: [ rows("organisation", contact: lea).sole["id"] ]
    assert_equal 1, json["dismissed"]
    assert_empty rows("organisation", contact: lea)
  end

  test "another hub's cards stay there, and the lens is required" do
    hubs(:catalunya).contacts.create!(kind: "organisation", organisation_name: "Ailleurs", email: "info@ailleurs.exemple.org")
    lea = person("Léa", "Durand", "lea@ailleurs.exemple.org")
    assert_nil rows("organisation", contact: lea).sole["organisation"]
    assert_equal 0, hubs(:catalunya).contact_suggestions.count

    InterfaceGrant.where(user: @me, hub: @hub, interface: "contacto").destroy_all
    get "/api/v1/my/contacts/suggestions"
    assert_response :forbidden
  end

  test "the nightly job looks, and the coverage counts" do
    ContactLink.create!(person: person("Léa", "Durand", "lea@exemple.org", city: "Huy"), organisation: organisation("École Exemple"))
    ContactCompletionJob.perform_now
    get "/api/v1/my/contacts/suggestions"
    coverage = json["contact_suggestions"]["coverage"]
    assert_equal [ @hub.contacts.outside_demo.people.count, 1 ], coverage.values_at("people", "with_organisation")
  end
end
