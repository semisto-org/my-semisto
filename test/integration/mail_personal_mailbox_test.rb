require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# One's own mailbox in the Mail space (2026-12-23): its owner alone connects it,
# reads it and takes it away, and shares a conversation by moving it to the team.
# Fictional people, fake Gmail.
class MailPersonalMailboxTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  MINE = "moi@exemple.org".freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @admin = users(:two)
    [ [ @admin, "admin" ], [ @me, "member" ] ].each do |u, role|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = role }.update!(role: role)
      grant_mail(u) unless InterfaceGrant.exists?(user: u, hub: @hub, interface: "mail")
    end
    @my_gmail = FakeGmail.new(MINE)
    Mailboxes.transport = FakeGoogle.new(@gmail, @my_gmail)
    @wallonie = create_mailbox(refresh_token: "1//wallonie@exemple.org")
    @mine = create_mailbox(MINE, name: "Ma boîte", owner: @me, refresh_token: "1//#{MINE}")
    enter @me
  end

  test "connecting it: Google, then the history, without an admin" do
    @mine.destroy!
    Mailboxes.transport = @my_gmail
    get "/api/v1/mail"
    assert_equal({ "can_connect" => true, "mailbox" => nil }, json["mail"]["personal"])

    sent = leave
    assert_enqueued_with(job: MailboxImportJob) { come_back(sent) }
    mailbox = @hub.personal_mailboxes.sole
    assert_redirected_to "/app/mail/mailboxes/#{mailbox.id}?connected=1"
    assert_equal [ MINE, @me, "active" ], [ mailbox.email_address, mailbox.owner, mailbox.status ]
    get "/api/v1/mail"
    assert_equal [ mailbox.id, MINE, true, true ], json["mail"]["personal"]["mailbox"].values_at("id", "email_address", "importing", "personal")
    assert_equal [ "Wallonie" ], json["mail"]["mailboxes"].map { |m| m["name"] }

    # Again, once Google has withdrawn the access.
    mailbox.access_lost!("gone")
    come_back(leave)
    assert mailbox.reload.active?
    Mailboxes.transport = FakeGmail.new("autre@exemple.org")
    come_back(leave)
    assert_equal "other_address", refused
  end

  test "an address of the team, or of a colleague, is nobody's own" do
    @mine.destroy!
    Mailboxes.transport = @gmail
    come_back(leave)
    assert_equal "shared", refused
    Mailboxes.transport = FakeGmail.new(@admin.email_address)
    come_back(leave)
    assert_equal "someone_else", refused
    create_mailbox(MINE, name: "Ma boîte", owner: @admin)
    Mailboxes.transport = @my_gmail
    come_back(leave)
    assert_equal "someone_else", refused
    assert_empty @hub.personal_mailboxes.where(owner: @me)
  end

  test "without the Mail lens, no way in nor back" do
    sent = leave
    InterfaceGrant.where(user: @me, interface: "mail").destroy_all
    come_back(sent)
    assert_equal "expired", refused
    write :post, "/mail/personal-mailbox/authorization"
    assert_response :forbidden
  end

  test "a personal mailbox cannot become a shared one behind its owner's back" do
    enter @admin
    Mailboxes.transport = @my_gmail
    write :post, "/hub_settings/mailboxes/authorization"
    come_back(Rack::Utils.parse_query(URI(json["url"]).query))
    assert_equal "personal", refused
    assert_equal @me, @mine.reload.owner
  end

  test "nobody else sees it, not even an admin of the hub" do
    conversation = receive(subject: "Rien que pour moi", attachments: [ { filename: "a.pdf" } ])
    message = conversation.messages.sole
    paths = [ "/mail/conversations/#{conversation.id}", "/mail/messages/#{message.id}", "/mail/attachments/#{message.mail_attachments.sole.id}",
              "/mail/conversations?view=mailbox&mailbox_id=#{@mine.id}" ]
    paths.each { |path| get("/api/v1#{path}"); assert_response :success, path }

    enter @admin
    paths.each { |path| get("/api/v1#{path}"); assert_response :not_found, path }
    get "/ouvrir/mail/#{conversation.id}"
    assert_response :not_found
    get "/api/v1/mail"
    assert_nil json["mail"]["personal"]["mailbox"]
    assert_no_match(/#{MINE}/, response.body)
    get "/api/v1/my/hub/settings/mailboxes"
    assert_no_match(/#{MINE}/, response.body)
    %w[unassigned sent search].each do |view|
      get "/api/v1/mail/conversations", params: { view: view, q: "rien" }
      assert_empty json["conversations"], view
    end
    get "/api/v1/mail/recipients", params: { q: "helene" }
    assert_empty json["recipients"]
    write :patch, "/hub_settings/mailboxes/#{@mine.id}", name: "x"
    assert_response :not_found
    [ [ :patch, "/mail/conversations/#{conversation.id}", { status: "done" } ], [ :post, "/mail/conversations/#{conversation.id}/transfer", { mailbox_id: @wallonie.id } ],
      [ :post, "/mail/deliveries", { mailbox_id: @mine.id, to: [ { email: "x@exemple.org" } ], subject: "x", body: "x" } ], [ :delete, "/mail/personal-mailbox", {} ] ].each do |verb, path, params|
      write verb, path, **params
      assert_response :not_found, path
    end
  end

  test "someone who borrows the account does not open it" do
    conversation = receive(subject: "Rien que pour moi")
    conversation.update!(status: "waiting", waiting_until: Date.current)
    conversation.resurface!
    get "/api/v1/my/notifications"
    assert_match "Rien que pour moi", response.body

    @admin.update!(superadmin: true)
    enter @admin
    post network_impersonations_path, params: { user_id: @me.id, hub_id: @hub.id }
    get "/api/v1/mail"
    assert_equal @me.id, json["mail"]["me"]
    assert_equal({ "can_connect" => false, "mailbox" => nil }, json["mail"]["personal"])
    get "/api/v1/mail/conversations/#{conversation.id}"
    assert_response :not_found
    get "/api/v1/my/notifications"
    assert_response :success
    assert_no_match(/Rien que pour moi/, response.body)
    write :delete, "/mail/personal-mailbox"
    assert_response :forbidden
  end

  test "it is mine alone to deal with: neither given, nor commented, nor filed" do
    conversation = receive(subject: "Bonjour", headers: { "List-Id" => "<lettre.exemple.org>" })
    get "/api/v1/mail"
    assert_equal [ 0, 0, 1 ], [ *json["mail"]["counts"].values_at("mine", "unassigned"), json["mail"]["personal"]["mailbox"]["to_handle"] ]
    write :patch, "/mail/conversations/#{conversation.id}", assignee_id: @admin.id
    assert_equal [ 422, "personal_mailbox" ], [ response.status, json["error"]["code"] ]
    write :post, "/mail/conversations/#{conversation.id}/comments", body: "Dis"
    assert_equal [ 422, "personal_mailbox" ], [ response.status, json["error"]["code"] ]
    write :post, "/mail/conversations/#{conversation.id}/newsletter"
    assert_equal [ 422, "personal_mailbox" ], [ response.status, json["error"]["code"] ]
    write :post, "/mail/batch", conversation_ids: [ conversation.id ], assignee_id: @admin.id
    assert_equal [ "personal_mailbox" ], json["refused"].map { |r| r["code"] }
    write :patch, "/mail/conversations/#{conversation.id}", status: "done"
    assert_response :success
    assert_equal "done", conversation.reload.status
    assert_nil conversation.assignee
  end

  test "a letter the team has filed leaves mine alone" do
    @gmail.deliver(thread: "n", from: "Les haies <lettre@haies.exemple.org>", headers: { "List-Id" => "<haies.exemple.org>" })
    sync @wallonie
    mine = receive(from: "Les haies <lettre@haies.exemple.org>", headers: { "List-Id" => "<haies.exemple.org>" })
    letter = MailNewsletter.file!(@wallonie.conversations.sole, by: @admin)
    assert_equal [ @wallonie ], letter.mailboxes.to_a
    next_one = receive(thread: "next", from: "Les haies <lettre@haies.exemple.org>", headers: { "List-Id" => "<haies.exemple.org>" })
    assert_equal [ nil, nil ], [ mine.reload.newsletter, next_one.newsletter ]
  end

  test "an answer leaves from my address and stays mine; a colleague's own address is answered" do
    conversation = receive(to: "#{MINE}, wallonie@exemple.org")
    get "/api/v1/mail/conversations/#{conversation.id}"
    assert_equal [ "wallonie@exemple.org" ], json["reply"]["cc"].map { |p| p["email"] }
    write :post, "/mail/deliveries", conversation_id: conversation.id, seen_message_id: conversation.latest_message.id, to: json["reply"]["to"], body: "Oui"
    assert_response :created
    travel(1.minute) { perform_enqueued_jobs }
    assert_match MINE, @my_gmail.sent.sole[:from].to_s
    assert_nil conversation.reload.assignee

    @gmail.deliver(thread: "s", to: "wallonie@exemple.org, #{MINE}")
    sync @wallonie
    assert_equal [ MINE ], @wallonie.conversations.sole.reply_to[:cc].map { |p| p["email"] }
  end

  test "shared with the team by moving it; what comes next in the thread stays mine until I share it too" do
    conversation = receive(thread: "t", subject: "Une commande de plants")
    transfer conversation, @wallonie
    assert_response :success
    perform_enqueued_jobs
    assert_equal [ @wallonie, false ], [ conversation.reload.mailbox, conversation.moving? ]
    enter @admin
    get "/api/v1/mail/conversations/#{conversation.id}"
    assert_response :success
    assert_equal [ [ nil, "Wallonie" ] ], json["transfers"].map { |t| t.values_at("from", "to") }
    assert_equal false, json["conversation"]["mailbox"]["personal"]

    following = receive(thread: "t", text: "Et entre nous, comment vas-tu ?", subject: "Re: Une commande de plants")
    assert_equal [ @mine, 1 ], [ following.mailbox, following.messages.visible.count ]
    assert_equal 1, conversation.messages.visible.count

    enter @me
    transfer following, @wallonie
    perform_enqueued_jobs
    joined = @wallonie.conversations.visible.sole
    assert_equal 2, joined.messages.visible.count
  end

  test "nothing goes from the team into a personal mailbox, except back to its owner" do
    @gmail.deliver(thread: "s")
    sync @wallonie
    shared = @wallonie.conversations.sole
    transfer shared, @mine
    assert_response :not_found
    assert_raises(MailTransfer::Refused) { MailTransfer.start!(shared, to: @mine, by: @me) }

    conversation = receive(thread: "t")
    transfer conversation, @wallonie, assignee_id: @admin.id
    perform_enqueued_jobs
    enter @admin
    write :post, "/mail/batch", conversation_ids: [ conversation.id ], undo_transfer: true
    assert_equal [ "personal_mailbox" ], json["refused"].map { |r| r["code"] }
    enter @me
    write :post, "/mail/batch", conversation_ids: [ conversation.id ], undo_transfer: true
    assert_equal [ conversation.id ], json["done"]
    assert_nil conversation.reload.assignee
    assert_empty conversation.notifications.where(recipient: @admin)
    perform_enqueued_jobs
    assert_equal [ @mine, false ], [ conversation.reload.mailbox, conversation.moving? ]
    enter @admin
    get "/api/v1/mail/conversations/#{conversation.id}"
    assert_response :not_found
  end

  test "taken away: our copy is erased, what was shared stays with the team" do
    shared = receive(thread: "t")
    transfer shared, @wallonie
    write :delete, "/mail/personal-mailbox"
    assert_equal [ 409, "being_moved" ], [ response.status, json["error"]["code"] ]
    perform_enqueued_jobs
    kept = receive(thread: "u")
    write :delete, "/mail/personal-mailbox"
    assert_response :no_content
    assert_not MailConversation.exists?(kept.id)
    assert_equal @wallonie, shared.reload.mailbox
    assert_not Mailbox.exists?(@mine.id)
  end

  test "someone writes to me: I am told, and no longer once it is read, there or here" do
    c = receive(subject: "La haie", from: "Odile Garnier <odile@exemple.org>")
    assert_equal [ [ @me.id, "mail_received", "La haie" ] ], told
    get "/api/v1/my/notifications"
    assert_includes response.body, "Nouvel email dans ta boîte"
    assert_includes response.body, "(Odile Garnier)"

    # Another email of the thread: one line, the latest.
    receive(from: "Odile Garnier <odile@exemple.org>")
    assert_equal 1, told.size
    MailMessage.where(mail_conversation: c).pluck(:gmail_id).each { |id| @my_gmail.remove_labels(id, "UNREAD") }
    sync @mine
    assert_empty told

    receive(from: "Odile Garnier <odile@exemple.org>")
    assert_equal 1, told.size
    @my_gmail.archive("t")
    sync @mine
    assert_empty told

    receive(from: "Odile Garnier <odile@exemple.org>")
    assert_equal 1, told.size
    write(:put, "/mail/conversations/#{c.id}/presence", writing: false)
    assert_empty told
  end

  test "letters, machines, what is already read or old, and my own emails say nothing" do
    receive(thread: "letter", headers: { "List-Unsubscribe" => "<https://lettre.exemple.org/x>" })
    receive(thread: "robot", headers: { "Auto-Submitted" => "auto-generated" })
    receive(thread: "tab", labels: %w[INBOX UNREAD CATEGORY_PROMOTIONS])
    receive(thread: "read", labels: %w[INBOX])
    receive(thread: "old", at: 2.hours.ago)
    receive(thread: "sent", from: MINE, labels: %w[SENT])
    assert_empty told

    @me.update!(muted_notification_kinds: %w[mail_received])
    receive(thread: "muted")
    @me.update!(muted_notification_kinds: [])
    @mine.update!(import_finished_at: nil)
    receive(thread: "importing")
    assert_empty told
  end

  test "it is no longer read once its owner has lost the Mail lens" do
    assert_includes Mailbox.in_use, @mine
    InterfaceGrant.where(user: @me, interface: "mail").destroy_all
    assert_equal [ @wallonie ], Mailbox.in_use.to_a
  end

  private

  def json = response.parsed_body
  def told = Notification.unread.where(kind: "mail_received").map { |n| [ n.recipient_id, n.kind, n.title ] }
  def sync(mailbox) = Mailboxes::HistorySync.new(mailbox.reload).call
  def refused = Rack::Utils.parse_query(URI(response.location).query)["refused"]
  def write(verb, path, **params) = public_send(verb, "/api/v1#{path}", params: params, headers: ORIGIN, as: :json)
  def transfer(conversation, mailbox, **rest) = write(:post, "/mail/conversations/#{conversation.id}/transfer", mailbox_id: mailbox.id, **rest)

  def enter(user)
    post session_path, params: { email_address: user.email_address, password: "password" }
    post switch_hub_path(@hub)
  end

  def leave
    write :post, "/mail/personal-mailbox/authorization"
    assert_response :success
    Rack::Utils.parse_query(URI(json["url"]).query)
  end

  def come_back(sent) = get("/mailboxes/callback", params: { state: sent["state"], code: "code" })

  def receive(thread: "t", **email)
    @my_gmail.deliver(thread: thread, **email)
    sync @mine
    @mine.conversations.find_by!(gmail_thread_id: thread)
  end
end
