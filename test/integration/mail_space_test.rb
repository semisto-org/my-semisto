require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# The Mail space (2026-12-23): the lists, a conversation, who handles it and
# where it stands. Fictional people, fake Gmail.
class MailSpaceTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @colleague = users(:two)
    [ @me, @colleague ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    [ @me, @colleague ].each { |u| grant_mail(u) unless InterfaceGrant.exists?(user: u, hub: @hub, interface: "mail") }
    @mailbox = create_mailbox
    enter(@me)
  end

  def enter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def read(path, **params) = get("/api/v1/mail#{path}", params: params).then { json if response.media_type == "application/json" }
  def write(verb, path, **params) = public_send(verb, "/api/v1/mail#{path}", params: params, headers: ORIGIN, as: :json)
  def list(**params) = read("/conversations", **params)["conversations"]
  def sync = Mailboxes::HistorySync.new(@mailbox.reload).call
  def thread(id) = @mailbox.conversations.find_by!(gmail_thread_id: id)

  # Received emails, copied here.
  def receive(*ids, **options)
    ids.each_with_index { |id, i| @gmail.deliver(thread: id, subject: "Sujet #{id}", at: (ids.size - i).minutes.ago, **options) }
    sync
  end

  test "the lens, and only the lens, opens the space" do
    receive("a")
    InterfaceGrant.where(user: @me, interface: "mail").delete_all
    id = thread("a").id
    [ "", "/conversations", "/conversations/#{id}", "/messages/#{thread("a").messages.first.id}" ].each do |path|
      read(path)
      assert_response :forbidden, path
    end
    write(:patch, "/conversations/#{id}", status: "done")
    assert_response :forbidden
  end

  test "another hub's mailbox does not exist here" do
    other = create_mailbox("autre@exemple.org", hub: hubs(:catalunya))
    foreign = other.conversations.create!(gmail_thread_id: "x", last_message_at: Time.current)
    message = foreign.messages.create!(mailbox: other, gmail_id: "x1", sent_at: Time.current)
    file = message.mail_attachments.create!(part_id: "1", filename: "a.pdf")

    assert_equal [ @mailbox.id ], read("")["mail"]["mailboxes"].map { |m| m["id"] }
    [ "/conversations/#{foreign.id}", "/messages/#{message.id}", "/attachments/#{file.id}" ].each { |path| read(path); assert_response :not_found, path }
    read("/conversations", view: "mailbox", mailbox_id: other.id)
    assert_response :not_found
    write(:patch, "/conversations/#{foreign.id}", status: "done")
    assert_response :not_found
  end

  test "mine, to take, each mailbox, sent: the lists and their counts" do
    receive("a", "b", "c")
    @gmail.deliver(thread: "s", from: "wallonie@exemple.org", to: "helene@ecole.exemple.org", labels: %w[SENT], subject: "Envoyé")
    sync
    write(:patch, "/conversations/#{thread("a").id}", assignee_id: @me.id)
    assert_equal @me.id, json["conversation"]["assignee"]["id"]
    write(:patch, "/conversations/#{thread("b").id}", assignee_id: @colleague.id)

    assert_equal [ "Sujet a" ], list.map { |c| c["subject"] }
    assert_equal [ "Sujet c" ], list(view: "unassigned").map { |c| c["subject"] }
    assert_equal [ "Sujet c", "Sujet b", "Sujet a" ], list(view: "mailbox", mailbox_id: @mailbox.id).map { |c| c["subject"] }
    assert_equal [ "Envoyé" ], list(view: "sent").map { |c| c["subject"] }
    mail = read("")["mail"]
    assert_equal({ "mine" => 1, "unassigned" => 1, "newsletters" => 0, "reviews" => 0 }, mail["counts"])
    assert_equal 3, mail["mailboxes"].first["to_handle"]
    assert_equal [ @me.id, @colleague.id ].sort, mail["people"].map { |p| p["id"] }.sort

    write(:patch, "/conversations/#{thread("a").id}", assignee_id: nil)
    assert_nil json["conversation"]["assignee"]
    stranger = User.create!(email_address: "sans-acces@exemple.org", password: SecureRandom.hex(12))
    write(:patch, "/conversations/#{thread("a").id}", assignee_id: stranger.id)
    assert_response :not_found, "only someone who opens the Mail space can be in charge"
  end

  test "« Traité » archives in Gmail, coming back returns it to the inbox, and the sync does not undo it" do
    receive("a")
    perform_enqueued_jobs { write(:patch, "/conversations/#{thread("a").id}", status: "done") }
    assert_equal [ "threads/a/modify", { removeLabelIds: [ "INBOX" ] } ], @gmail.posts.last
    sync
    assert thread("a").done?
    assert_empty list(view: "mailbox", mailbox_id: @mailbox.id)
    assert_equal [ "Sujet a" ], list(view: "mailbox", mailbox_id: @mailbox.id, status: "done").map { |c| c["subject"] }

    perform_enqueued_jobs { write(:patch, "/conversations/#{thread("a").id}", status: "to_handle") }
    assert_includes @gmail.labels("m1"), "INBOX"
    assert_equal 2, @gmail.posts.size
  end

  test "changing one's mind at once ends in the right place" do
    receive("a")
    write(:patch, "/conversations/#{thread("a").id}", status: "done")
    write(:patch, "/conversations/#{thread("a").id}", status: "to_handle")
    perform_enqueued_jobs
    assert_empty @gmail.posts
    assert_includes @gmail.labels("m1"), "INBOX"
  end

  test "« En attente » until a day, then back and unread" do
    receive("a")
    id = thread("a").id
    write(:put, "/conversations/#{id}/read")
    write(:patch, "/conversations/#{id}", status: "waiting", waiting_until: Date.current.iso8601)
    assert_response :unprocessable_content
    write(:patch, "/conversations/#{id}", status: "waiting", waiting_until: 3.days.from_now.to_date.iso8601)
    assert_equal 3.days.from_now.to_date.iso8601, json["conversation"]["waiting_until"]

    MailRemindersJob.perform_now(2.days.from_now.to_date)
    assert thread("a").waiting?
    MailRemindersJob.perform_now(3.days.from_now.to_date)
    assert thread("a").to_handle?
    assert_nil thread("a").waiting_until
    assert list(view: "unassigned").first["unread"]
  end

  test "read is each person's own, and an answer makes it unread again" do
    receive("a")
    id = thread("a").id
    assert list(view: "unassigned").first["unread"]
    write(:put, "/conversations/#{id}/read")
    assert_not list(view: "unassigned").first["unread"]
    enter(@colleague)
    assert list(view: "unassigned").first["unread"]
    enter(@me)
    travel 1.hour do
      @gmail.deliver(thread: "a", at: Time.current)
      sync
      assert list(view: "unassigned").first["unread"]
    end
    write(:put, "/conversations/#{id}/read")
    write(:delete, "/conversations/#{id}/read")
    assert list(view: "unassigned").first["unread"]
  end

  test "a long conversation: the last emails open, the older ones on request" do
    5.times { |i| @gmail.deliver(thread: "a", text: "Message #{i}", at: (10 - i).minutes.ago) }
    sync
    messages = read("/conversations/#{thread("a").id}")["messages"]
    assert_equal [ nil, nil, "Message 2", "Message 3", "Message 4" ], messages.map { |m| m.dig("body", "text") }
    assert_equal "Message 0", messages.first["excerpt"]
    assert_equal "Message 0", read("/messages/#{messages.first["id"]}")["message"]["body"]["text"]
  end

  test "an attachment comes from Gmail; what could run is only ever downloaded" do
    @gmail.deliver(thread: "a", html: '<p>Voici <img src="cid:logo"></p>',
                   attachments: [ { filename: "plan.pdf" }, { filename: "page.html", type: "text/html" }, { filename: "logo.png", type: "image/png", content_id: "logo" } ])
    sync
    message = read("/conversations/#{thread("a").id}")["messages"].sole
    assert_equal %w[plan.pdf page.html], message["attachments"].map { |a| a["filename"] }
    assert_match %r{src="/api/v1/mail/attachments/\d+"}, message["body"]["html"]

    plan, page = message["attachments"]
    get plan["url"]
    assert_equal [ "application/pdf", "bytes of att-2" ], [ response.media_type, response.body ]
    assert_match(/\Ainline/, response.headers["Content-Disposition"])
    get plan["url"], params: { download: 1 }
    assert_match(/\Aattachment/, response.headers["Content-Disposition"])
    get page["url"]
    assert_equal "application/octet-stream", response.media_type
    assert_match(/\Aattachment/, response.headers["Content-Disposition"])
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]
  end

  test "a search narrows to a sender, some days, a file, with or without words" do
    @gmail.deliver(thread: "a", from: "Hélène Marchal <helene@ecole.exemple.org>", subject: "Plan", at: Time.zone.parse("2026-11-03 23:30"), attachments: [ { filename: "plan.pdf" } ])
    @gmail.deliver(thread: "a", from: "Odile Garnier <odile@exemple.org>", subject: "Plan", at: Time.zone.parse("2026-11-10 09:00"))
    @gmail.deliver(thread: "b", from: "Odile Garnier <odile@exemple.org>", subject: "Greffons", at: Time.zone.parse("2026-11-04 00:10"))
    sync
    found = ->(**p) { list(view: "search", **p).map { |c| c["subject"] } }

    assert_equal %w[Plan Greffons], found.(from: "Odile@exemple.org")
    assert_equal %w[Plan], found.(from: "odile@exemple.org", q: "plan")
    assert_equal %w[Plan], found.(files: 1)
    # Said of one email: the file is Hélène's, the 10th is Odile's.
    assert_empty found.(files: 1, from: "odile@exemple.org")
    assert_empty found.(files: 1, since: "2026-11-10")
    assert_equal %w[Plan], found.(through: "2026-11-03")
    assert_equal %w[Greffons], found.(since: "2026-11-04", through: "2026-11-04")
    assert_equal %w[Plan Greffons], found.(mailbox_id: @mailbox.id)
    assert_empty found.()
    assert_empty found.(since: "hier")
    assert_empty found.(q: "&", files: 1)

    senders = ->(**p) { read("/senders", **p)["senders"].map { |s| s["email"] } }
    assert_equal %w[odile@exemple.org helene@ecole.exemple.org], senders.()
    assert_equal %w[helene@ecole.exemple.org], senders.(sender: "helene mar")
    assert_equal %w[helene@ecole.exemple.org], senders.(files: 1, from: "odile@exemple.org")
    assert_empty senders.(mailbox_id: create_mailbox("academy@exemple.org", hub: @hub).id)
  end

  test "one never searches the personal mailbox of someone else" do
    create_mailbox("perso@exemple.org", hub: @hub, owner: @colleague).then do |box|
      c = box.conversations.create!(gmail_thread_id: "p", last_message_at: Time.current)
      c.messages.create!(mailbox: box, gmail_id: "p1", from_email: "secret@exemple.org", sent_at: Time.current)
      assert_empty list(view: "search", from: "secret@exemple.org")
      assert_empty read("/senders", sender: "secret")["senders"]
      read("/conversations", view: "search", mailbox_id: box.id)
      assert_response :not_found
    end
  end

  test "the search looks everywhere, by the beginning of words, without accents" do
    receive("a", text: "Une forêt comestible à l'école")
    receive("b", text: "Une facture")
    write(:patch, "/conversations/#{thread("a").id}", status: "done")
    assert_equal [ "Sujet a" ], list(view: "search", q: "FORET ecol").map { |c| c["subject"] }
    assert_equal [ "Sujet b" ], list(view: "search", q: "factu").map { |c| c["subject"] }
    assert_equal 2, list(view: "search", q: "helene@ecole").size
    assert_empty list(view: "search", q: "foret facture")
    assert_empty list(view: "search", q: "' & | ! :*")
    assert_equal 2, list(view: "search", q: "helene@ecole", mailbox_id: @mailbox.id).size
    assert_empty list(view: "search", q: "helene@ecole", mailbox_id: create_mailbox("academy@exemple.org", hub: @hub).id)
  end

  test "a long list comes page by page, without a hole or a repeat" do
    stub_const(MailSpace, :PAGE, 2) do
      receive("a", "b", "c", "d", "e")
      seen = []
      before = nil
      loop do
        page = read("/conversations", view: "unassigned", before: before)
        seen.concat(page["conversations"].map { |c| c["subject"].last })
        break unless (before = page["next"])
      end
      assert_equal %w[e d c b a], seen
      read("/conversations", view: "unassigned", before: "n'importe_quoi")
      assert_response :success
    end
  end

  test "someone looking asks Gmail for news, not more often than needed" do
    @mailbox.update!(synced_at: 5.seconds.ago)
    assert_no_enqueued_jobs(only: MailboxSyncJob) { write(:post, "/sync") }
    @mailbox.update!(synced_at: 20.seconds.ago)
    assert_enqueued_with(job: MailboxSyncJob, args: [ @mailbox ]) { write(:post, "/sync") }
    assert_response :accepted
  end
end
