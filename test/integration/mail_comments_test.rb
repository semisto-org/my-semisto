require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# What the team says to itself under an email, and who hears of what
# (2026-12-23). Fictional people, fake Gmail.
class MailCommentsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @colleague = users(:two)
    @outsider = User.create!(email_address: "zoe@exemple.org", password: "password", first_name: "Zoé", last_name: "Dubois")
    [ @me, @colleague, @outsider ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    [ @me, @colleague ].each { |u| grant_mail(u) unless InterfaceGrant.exists?(user: u, hub: @hub, interface: "mail") }
    @me.update!(first_name: "Camille", last_name: "Renard")
    @colleague.update!(first_name: "Lucas", last_name: "Petit")
    Notification.delete_all
    @mailbox = create_mailbox
    write_in(at: 1.hour.ago)
    @conversation = @mailbox.conversations.first!
    enter(@me)
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def write_in(at: Time.current)
    @gmail.deliver(thread: "t", from: "Hélène Marchal <helene@ecole.exemple.org>", to: "wallonie@exemple.org", subject: "La cour de l'école",
                   text: "On commence quand ?", at: at)
    Mailboxes::HistorySync.new(@mailbox.reload).call
  end

  def json = JSON.parse(response.body)
  def write(verb, path, **params) = public_send(verb, "/api/v1/mail#{path}", params: params, headers: ORIGIN, as: :json)
  def comment(body) = write(:post, "/conversations/#{@conversation.id}/comments", body: body).then { json["comment"] }
  def opened = get("/api/v1/mail/conversations/#{@conversation.id}").then { json }
  def told(user) = Notification.where(recipient: user).order(:id).map { |n| [ n.kind, n.title ] }
  def bell = get("/api/v1/my/notifications").then { json["my_notifications"] }

  test "a comment stays inside, in its place, counted on the row" do
    mine = comment("  Je m'en occupe demain.  ")
    assert_response :created
    assert_equal [ "Je m'en occupe demain.", true, false, "Camille Renard" ], [ *mine.values_at("body", "mine", "edited"), mine.dig("author", "name") ]
    assert_equal [ mine["id"] ], opened["comments"].map { |c| c["id"] }
    assert_equal 1, opened.dig("conversation", "comments_count")
    assert_empty @gmail.sent, "nothing leaves for the correspondent"

    comment("   ")
    assert_response :unprocessable_content
    comment("x" * (MailComment::BODY_MAX + 1))
    assert_response :unprocessable_content
  end

  test "one corrects and removes one's own comments, not those of others" do
    mine = comment("Demain")
    write(:patch, "/comments/#{mine["id"]}", body: "Jeudi")
    assert_equal [ "Jeudi", true ], json["comment"].values_at("body", "edited")
    write(:patch, "/comments/#{mine["id"]}", body: " ")
    assert_response :unprocessable_content
    assert_equal "Jeudi", opened["comments"].sole["body"]

    enter(@colleague)
    assert_not opened["comments"].sole["mine"]
    write(:patch, "/comments/#{mine["id"]}", body: "Non")
    assert_response :forbidden
    write(:delete, "/comments/#{mine["id"]}")
    assert_response :forbidden

    enter(@me)
    write(:delete, "/comments/#{mine["id"]}")
    assert_response :no_content
    assert_empty opened["comments"]
  end

  test "without the lens, no comment and no call" do
    comment("@Zoé tu regardes ?")
    assert_empty told(@outsider)

    other = MailComment.last
    enter(@outsider)
    comment("Bonjour")
    assert_response :forbidden
    write(:delete, "/comments/#{other.id}")
    assert_response :forbidden
  end

  test "a mention tells the one it calls, a comment those the conversation concerns" do
    comment("@Lucas tu regardes ?")
    assert_equal [ [ "mention", "La cour de l'école" ] ], told(@colleague)
    assert_empty told(@me)

    enter(@colleague)
    comment("Oui")
    assert_equal [ [ "comment", "La cour de l'école" ] ], told(@me)
    comment("C'est fait")
    assert_equal 1, told(@me).size, "one line per conversation"
  end

  test "correcting a comment only tells those it did not call before" do
    mine = comment("Tu regardes ?")
    write(:patch, "/comments/#{mine["id"]}", body: "@Lucas tu regardes ?")
    assert_equal [ "mention" ], told(@colleague).map(&:first)
    Notification.delete_all
    write(:patch, "/comments/#{mine["id"]}", body: "@Lucas tu regardes demain ?")
    assert_empty told(@colleague)
  end

  test "giving a conversation tells the person, taking it back withdraws the line" do
    write(:patch, "/conversations/#{@conversation.id}", assignee_id: @colleague.id)
    assert_equal [ "assignment" ], told(@colleague).map(&:first)
    assert_equal "t'a attribué", PersonalNotifications.new(@colleague, mail: true).as_json[:is_yours].sole[:sentence]
    write(:patch, "/conversations/#{@conversation.id}", assignee_id: @colleague.id)
    assert_equal 1, told(@colleague).size
    write(:patch, "/conversations/#{@conversation.id}", assignee_id: @me.id)
    assert_empty told(@colleague)
    assert_empty told(@me), "nobody is told of what they do themselves"
  end

  test "a new email tells the person it is given to, and nobody when it is nobody's" do
    write_in
    assert_equal 0, Notification.count
    @conversation.update!(assignee: @colleague)
    write_in
    write_in
    assert_equal [ [ "mail_message", "La cour de l'école" ] ], told(@colleague)

    @colleague.update!(muted_notification_kinds: %w[mail_message])
    Notification.delete_all
    write_in
    assert_empty told(@colleague)
  end

  test "the day chosen to come back to it tells its owner" do
    @conversation.update!(assignee: @me, status: "waiting", waiting_until: Date.current)
    @conversation.resurface!
    assert_equal [ "mail_reminder" ], told(@me).map(&:first)
  end

  test "whoever has the conversation on screen is not told, and opening it reads the lines" do
    comment("@Lucas tu regardes ?")
    enter(@colleague)
    line = bell["is_yours"].sole
    assert_equal [ "mention", "La cour de l'école", @conversation.id, "Wallonie", nil ], line.values_at("kind", "title", "mail_conversation_id", "project", "recording_id")

    write(:put, "/conversations/#{@conversation.id}/presence", writing: false)
    assert_equal 1, json["notifications_read"]
    assert_empty bell["is_yours"]
    write(:put, "/conversations/#{@conversation.id}/presence", writing: false)
    assert_equal 0, json["notifications_read"]

    MailNotice.tell(@conversation, kind: "mention", to: @colleague, actor: @me)
    assert_equal 0, Notification.unread.where(recipient: @colleague).count
  end

  test "the door opens the conversation in its hub, only with the lens there" do
    get "/open/mail/#{@conversation.id}"
    assert_redirected_to "/app/mail/conversations/#{@conversation.id}"
    MailNotice.tell(@conversation, kind: "mention", to: @me, actor: @colleague)
    line = Notification.unread.find_by!(recipient: @me)
    get "/open/notification/#{line.id}"
    assert_redirected_to "/app/mail/conversations/#{@conversation.id}#comments"
    assert_predicate line.reload, :read?

    enter(@outsider)
    get "/open/mail/#{@conversation.id}"
    assert_response :not_found
  end

  test "one line per conversation in the bell, read together" do
    @conversation.update!(assignee: @me)
    write_in
    MailNotice.tell(@conversation, kind: "comment", to: @me, actor: @colleague)
    line = bell["is_yours"].sole
    assert_equal 2, Notification.unread.where(recipient: @me).count
    post "/api/v1/my/notifications/read", params: { ids: line["ids"] }, headers: ORIGIN, as: :json
    assert_equal 0, Notification.unread.where(recipient: @me).count
  end

  test "losing the lens, or coming with a token that does not carry it, hides every subject" do
    MailNotice.tell(@conversation, kind: "mention", to: @me, actor: @colleague)
    assert_equal 1, bell["is_yours"].size

    token = ApiToken.create!(user: @me, hub: @hub, name: "outside").raw_token
    get "/api/v1/notifications", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :success
    assert_not_includes response.body, "La cour"

    home = -> { get("/api/v1/home").then { json.dig("home", "can_act") || json["home"] } }
    assert_includes home.call.to_s, "La cour"
    assert_equal 1, Notification.unread_count_for(@me, @hub)

    InterfaceGrant.where(user: @me, hub: @hub, interface: "mail").delete_all
    assert_not_includes home.call.to_s, "La cour"
    assert_equal 0, Notification.unread_count_for(@me, @hub)
    assert_empty bell["is_yours"]
    get "/api/v1/my/notifications/history"
    assert_not_includes response.body, "La cour"
    assert_empty DailyDigest.new(user: @me).unread_notifications
  end
end
