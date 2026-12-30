require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# The « Relation » tab of a contact's card (Michael, 2026-12-24, CRM lot 1):
# typed and dated notes, the emails and the registrations in the same feed,
# the next action as a real task, the referent and the role in an organisation.
class ApiMyContactRelationshipTest < ActionDispatch::IntegrationTest
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me, @colleague = users(:one), users(:two)
    [ @me, @colleague ].each do |user|
      InterfaceGrant.find_or_create_by!(user: user, hub: @hub, interface: "contacto") { |g| g.granted_by = user }
      member = user.member || user.create_member!(first_name: user.first_name, last_name: user.last_name, email: user.email_address)
      user.update!(member: member)
      MemberEnrollment.find_or_create_by!(member: member, hub: @hub)
    end
    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org")
    @school = @hub.contacts.create!(kind: "organisation", organisation_name: "École des Tilleuls")
    ContactLink.create!(person: @lea, organisation: @school)
    @elsewhere = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Bruno", last_name: "Ailleurs", email: "bruno@exemple.org")
    @library = Library.ensure_for!(@hub, creator: @me).tap { |l| l.ensure_todoset!(@me) }.reload
    @garden = @hub.projects.create!(name: "Jardin des Tilleuls", kind: "circle", creator: @me, access: "all_access").tap do |p|
      p.tools.find_by(kind: "todoset") || p.install_tool!(kind: "todoset", name: "todoset", creator: @me)
    end
    enter @me
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")
  def relationship(contact = @lea)
    get "/api/v1/my/contacts/#{contact.id}/relationship"
    json["contact_relationship"]
  end

  def note(contact = @lea, **params)
    post "/api/v1/my/contacts/#{contact.id}/interactions", params: { kind: "call", body: "<p>Appel avec la directrice</p>" }.merge(params), headers: ORIGIN, as: :json
  end

  test "a dated note sits in the feed at the day it happened, newest first, signed by its author" do
    @lea.update_column(:created_at, Time.zone.parse("2026-11-02 09:00"))
    note(occurred_at: "2026-12-10", kind: "meeting", body: "<p>Rendez-vous sur place</p>")
    assert_response :created
    note(occurred_at: "2026-12-20")
    feed = relationship["feed"]
    assert_equal %w[call meeting created], feed.pluck("kind")
    assert_equal Time.zone.parse("2026-12-20 12:00"), Time.iso8601(feed.first["at"])
    assert_equal [ @me.id, true ], [ feed.first.dig("author", "id"), feed.first["mine"] ]
    assert_includes feed.first["body_html"], "Appel avec la directrice"
  end

  test "a LinkedIn conversation is noted like any exchange (Michael, 2026-12-30)" do
    note(kind: "linkedin", body: "<p>Échange LinkedIn sur la plantation</p>")
    assert_response :created
    assert_equal "linkedin", json.dig("interaction", "kind")
  end

  test "an empty or unknown note is refused" do
    note(body: "<p> </p>")
    assert_equal [ 422, "invalid" ], [ response.status, code ]
    note(kind: "fax")
    assert_equal [ 422, "invalid" ], [ response.status, code ]
  end

  test "only its author corrects or removes a note" do
    note
    id = json.dig("interaction", "interaction_id")
    enter @colleague
    patch "/api/v1/my/contacts/#{@lea.id}/interactions/#{id}", params: { body: "<p>Pirate</p>" }, headers: ORIGIN, as: :json
    assert_equal [ 403, "author_only" ], [ response.status, code ]
    assert_equal false, relationship["feed"].find { |i| i["type"] == "interaction" }["mine"]
    enter @me
    patch "/api/v1/my/contacts/#{@lea.id}/interactions/#{id}", params: { kind: "visit" }, headers: ORIGIN, as: :json
    assert_equal "visit", json.dig("interaction", "kind")
    delete "/api/v1/my/contacts/#{@lea.id}/interactions/#{id}", headers: ORIGIN
    assert_response :no_content
    assert_equal %w[created], relationship["feed"].pluck("kind")
  end

  test "a colleague called by @name is told, once, on the contact's card" do
    assert_difference -> { Notification.where(recipient_id: @colleague.id).count }, 1 do
      note(body: "<p>À rappeler, @#{@colleague.handle}</p>")
      id = json.dig("interaction", "interaction_id")
      patch "/api/v1/my/contacts/#{@lea.id}/interactions/#{id}", params: { body: "<p>À rappeler vite, @#{@colleague.handle}</p>" }, headers: ORIGIN, as: :json
    end
  end

  test "the referent is a person of the hub with the Contacts lens" do
    patch "/api/v1/my/contacts/#{@lea.id}/referent", params: { user_id: @colleague.id }, headers: ORIGIN, as: :json
    assert_equal @colleague.id, json.dig("referent", "id")
    assert_equal @colleague.id, relationship.dig("referent", "id")
    stranger = User.create!(first_name: "Zoé", last_name: "Dehors", email_address: "zoe@exemple.org", password: "secret-secret-1")
    patch "/api/v1/my/contacts/#{@lea.id}/referent", params: { user_id: stranger.id }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    patch "/api/v1/my/contacts/#{@lea.id}/referent", params: { user_id: nil }, headers: ORIGIN, as: :json
    assert_nil @lea.reload.referent
  end

  test "the role in an organisation is said on the link" do
    patch "/api/v1/my/contacts/#{@lea.id}/organisations/#{@school.id}", params: { role: "  Directrice " }, headers: ORIGIN, as: :json
    assert_equal "Directrice", json["role"]
    assert_equal [ [ "École des Tilleuls", "Directrice" ] ], relationship["organisations"].map { |o| o.values_at("name", "role") }
    patch "/api/v1/my/contacts/#{@lea.id}/organisations/#{@elsewhere.id}", params: { role: "x" }, headers: ORIGIN, as: :json
    assert_response :not_found
  end

  test "the next action is a real task, shown on the card until done, and checked from there" do
    get "/api/v1/my/contacts/task-places"
    assert_includes json["places"], { "value" => "project:#{@garden.id}", "name" => "Jardin des Tilleuls", "kind" => "project" }
    post "/api/v1/my/contacts/#{@lea.id}/tasks", params: { title: "Envoyer l'offre", place: "project:#{@garden.id}", due_on: "2027-01-08", assignee_id: @colleague.id }, headers: ORIGIN, as: :json
    assert_response :created
    todo = Todo.last
    assert_equal [ [ @colleague ], Date.new(2027, 1, 8) ], [ todo.assignees.to_a, todo.due_on ]
    assert_includes todo.notes.body.to_html, "/app/contacts/#{@lea.id}"
    task = relationship["tasks"].sole
    assert_equal [ "Envoyer l'offre", false, "Jardin des Tilleuls" ], task.values_at("title", "done", "place")
    post "/api/v1/my/contacts/#{@lea.id}/tasks/#{task['id']}/done", headers: ORIGIN
    assert_equal true, json.dig("task", "done")
    assert todo.reload.completed?
  end

  test "a reminder of one's own is seen by its owner alone" do
    post "/api/v1/my/contacts/#{@lea.id}/tasks", params: { title: "Rappeler Léa", place: "mine" }, headers: ORIGIN, as: :json
    assert_response :created
    assert_equal 1, relationship["tasks"].size
    enter @colleague
    assert_empty relationship["tasks"]
  end

  test "the emails come with the Mail lens, the registrations with the Academy lens" do
    assert_equal({ "mail" => false, "academy" => false }, relationship["sources"])
    grant_mail(@me)
    mailbox = create_mailbox
    @gmail.deliver(thread: "t1", from: "Léa Exemple <lea@exemple.org>", subject: "Notre cour d'école")
    Mailboxes::HistorySync.new(mailbox.reload).call
    emails = relationship["feed"].select { |i| i["type"] == "email" }
    assert_equal [ "Notre cour d'école" ], emails.pluck("title")
    assert_equal "/app/mail/conversations/#{mailbox.conversations.sole.id}", emails.first["url"]
  end

  test "without the Contacts lens, nothing; another hub's contact is a 404; nothing is written while borrowing an account" do
    get "/api/v1/my/contacts/#{@elsewhere.id}/relationship"
    assert_response :not_found
    note(@elsewhere)
    assert_response :not_found
    InterfaceGrant.where(user: @me, hub: @hub, interface: "contacto").destroy_all
    get "/api/v1/my/contacts/#{@lea.id}/relationship"
    assert_response :forbidden
  end

  test "a merge keeps what was said and the referent" do
    twin = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea.bis@exemple.org", referent: @colleague)
    note(twin)
    @lea.merge_into!(twin, actor: @me)
    assert_equal [ "call" ], @lea.reload.interactions.pluck(:kind)
    assert_equal @colleague, @lea.referent
  end
end
