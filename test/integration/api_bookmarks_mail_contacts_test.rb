require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# Bookmarks on contacts and on email conversations (Michael, 2026-12-30): one's
# own, set from the lens that opens the thing, listed with the others, and never
# more than what the screens show. Fictional people, fake Gmail.
class ApiBookmarksMailContactsTest < ActionDispatch::IntegrationTest
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @colleague = users(:two)
    [ @me, @colleague ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      InterfaceGrant.where(user: u, hub: @hub).delete_all
      %w[mail contacto].each { |i| grant(u, i) }
    end
    @mailbox = create_mailbox
    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple")
    enter @me
  end

  def grant(user, lens) = InterfaceGrant.create!(user: user, hub: @hub, interface: lens, granted_by: user)
  def revoke(user, lens) = InterfaceGrant.where(user: user, hub: @hub, interface: lens).delete_all

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def write(verb, path) = public_send(verb, "/api/v1#{path}", headers: ORIGIN, as: :json)

  def listed
    get "/api/v1/my/bookmarks"
    assert_response :success
    json["bookmarks"]
  end

  def conversation(mailbox = @mailbox, **attributes)
    mailbox.conversations.create!({ gmail_thread_id: SecureRandom.hex(4), subject: "Visite du verger", correspondent_name: "Odile Garnier",
                                    correspondent_email: "odile@exemple.org", last_message_at: Time.current }.merge(attributes))
  end

  test "an email conversation: set twice, listed once, for me alone, then removed" do
    c = conversation
    2.times { write(:post, "/mail/conversations/#{c.id}/bookmark"); assert_response :created }

    mark = listed.sole
    assert_equal [ "MailConversation", c.id, "Mail", "Visite du verger", "Odile Garnier · Wallonie", "/mail/conversations/#{c.id}" ],
                 mark.values_at("type", "id", "type_label", "title", "detail", "lien")
    get "/api/v1/mail/conversations/#{c.id}"
    assert json["conversation"]["bookmarked"]

    enter @colleague
    assert_empty listed
    get "/api/v1/mail/conversations/#{c.id}"
    assert_not json["conversation"]["bookmarked"]
    write(:delete, "/my/bookmarks/#{mark["bookmark_id"]}")
    assert_response :not_found

    enter @me
    write(:delete, "/mail/conversations/#{c.id}/bookmark")
    assert_response :success
    assert_empty listed
  end

  test "without the Mail lens nothing is set nor listed, and the bookmark can still be removed" do
    c = conversation
    write(:post, "/mail/conversations/#{c.id}/bookmark")
    id = listed.sole["bookmark_id"]
    revoke @me, "mail"

    assert_empty listed
    write(:post, "/mail/conversations/#{c.id}/bookmark")
    assert_response :forbidden
    write(:delete, "/my/bookmarks/#{id}")
    assert_response :no_content
    assert_empty Bookmark.where(user: @me)
  end

  test "a colleague's personal mailbox and another hub are not there" do
    private_one = conversation(create_mailbox("deux@exemple.org", owner: @colleague))
    foreign = conversation(create_mailbox("autre@exemple.org", hub: hubs(:catalunya)))
    [ private_one, foreign ].each do |c|
      write(:post, "/mail/conversations/#{c.id}/bookmark")
      assert_response :not_found
      Bookmark.create!(user: @me, bookmarkable: c)
    end
    assert_empty listed
  end

  test "it follows two conversations that become one, and leaves with a mailbox that turns private" do
    kept, twin = conversation, conversation
    Bookmark.create!(user: @me, bookmarkable: twin)
    [ kept, twin ].each { |c| Bookmark.create!(user: @colleague, bookmarkable: c) }
    kept.absorb!(twin)
    assert_equal [ @me.id, @colleague.id ].sort, Bookmark.where(bookmarkable_type: "MailConversation").where(bookmarkable_id: kept.id).pluck(:user_id).sort
    assert_equal 2, Bookmark.where(bookmarkable_type: "MailConversation").count

    kept.update!(mailbox: create_mailbox("un@exemple.org", owner: @me))
    kept.make_private!
    assert_equal [ @me.id ], kept.bookmarks.pluck(:user_id)
  end

  test "a contact: set from the Contacts lens, listed with its card, unseen without the lens" do
    2.times { write(:post, "/my/contacts/#{@lea.id}/bookmark"); assert_response :created }
    get "/api/v1/my/contacts/#{@lea.id}"
    assert json["contacts_fiche"]["bookmarked"]
    assert_equal [ "Contact", "Contact", @lea.reload.display_name, "/contacts/#{@lea.id}" ], listed.sole.values_at("type", "type_label", "title", "lien")

    revoke @me, "contacto"
    assert_empty listed
    write(:post, "/my/contacts/#{@lea.id}/bookmark")
    assert_response :forbidden

    grant @me, "contacto"
    write(:delete, "/my/contacts/#{@lea.id}/bookmark")
    assert_response :success
    assert_empty listed

    foreign = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Bruno", last_name: "Ailleurs")
    write(:post, "/my/contacts/#{foreign.id}/bookmark")
    assert_response :not_found
  end

  test "from the Academy: only its directory, and the card of the Academy" do
    revoke @me, "contacto"
    grant @me, "academio"
    write(:post, "/my/academy/contacts/#{@lea.id}/bookmark")
    assert_response :not_found

    @lea.ranger_dans_academy!
    write(:post, "/my/academy/contacts/#{@lea.id}/bookmark")
    assert_response :created
    get "/api/v1/my/academy/contacts/#{@lea.id}"
    assert json["academy_contact"]["bookmarked"]
    assert_equal "/academy/contacts/#{@lea.id}", listed.sole["lien"]
    write(:delete, "/my/academy/contacts/#{@lea.id}/bookmark")
    assert_empty listed
  end

  test "most recent first, whatever they are on" do
    c = conversation
    write(:post, "/my/contacts/#{@lea.id}/bookmark")
    write(:post, "/mail/conversations/#{c.id}/bookmark")
    assert_equal %w[MailConversation Contact], listed.map { |b| b["type"] }
  end
end
