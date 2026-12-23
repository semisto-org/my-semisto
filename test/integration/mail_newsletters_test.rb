require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# Newsletters leave the mailboxes (Michael, 2026-12-23): the issues already
# received and the next ones, in whichever mailbox. Fictional people, fake Gmail.
class MailNewslettersTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  LIST = { "List-ID" => "Haies vives <haies.listes.exemple.org>" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @colleague = users(:two)
    [ @me, @colleague ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      grant_mail(u) unless InterfaceGrant.exists?(user: u, hub: @hub, interface: "mail")
    end
    @nursery_gmail = FakeGmail.new("pepiniere@exemple.org")
    Mailboxes.transport = FakeGoogle.new(@gmail, @nursery_gmail)
    @wallonie = create_mailbox(refresh_token: "1//wallonie@exemple.org")
    @nursery = create_mailbox("pepiniere@exemple.org", name: "Pépinière", color: "amber", refresh_token: "1//pepiniere@exemple.org")
    @resolver = Mailboxes::OneClick.resolver
    post session_path, params: { email_address: @me.email_address, password: "password" }
    post switch_hub_path(@hub)
  end

  teardown { Mailboxes::OneClick.resolver = @resolver }

  test "a letter leaves the mailboxes, past issues and next ones" do
    letter("w1", at: 3.days.ago, subject: "Des haies qui nourrissent")
    letter("w2", at: 1.hour.ago)
    letter("p1", box: @nursery_gmail, at: 40.days.ago, subject: "Le paillage")
    @gmail.deliver(thread: "person", from: "Jeanne <lettre@haies.exemple.org>", subject: "Se voir ?", text: "On passe jeudi ?")
    sync
    issue = conversation("w2")
    issue.update!(assignee: @colleague)
    conversation("w1").change_status!("done")
    perform_enqueued_jobs

    get "/api/v1/mail/conversations/#{issue.id}/newsletter"
    assert_equal [ "Réseau des haies", "list", 3, [ [ "Wallonie", 2 ], [ "Pépinière", 1 ] ] ],
                 [ *json["newsletter"].values_at("name", "by", "issues"), json["newsletter"]["mailboxes"].map(&:values) ]

    file issue
    assert_response :success
    assert_equal 3, json["newsletter"]["issues"]
    assert_equal [ "Se voir ?" ], subjects(view: "mailbox", mailbox_id: @wallonie.id)
    assert_empty subjects(view: "mailbox", mailbox_id: @wallonie.id, status: "done")
    assert_equal [ "Se voir ?" ], subjects(view: "unassigned")
    assert_equal [ "Planter en hiver", "Des haies qui nourrissent", "Le paillage" ], subjects(view: "newsletters")
    assert_equal [ 1, 0 ], [ overview["counts"]["unassigned"], overview["counts"]["newsletters"] ], "what was there before is not news"

    perform_enqueued_jobs
    assert_equal [ %w[UNREAD L1], %w[UNREAD L1], %w[UNREAD L1] ], [ @gmail.labels("w1"), @gmail.labels("w2"), @nursery_gmail.labels("p1") ]
    assert_equal({ "L1" => "Newsletters" }, @gmail.label_names)

    # The next one, in the other mailbox.
    letter("p2", box: @nursery_gmail, at: 1.minute.from_now, subject: "La taille")
    assert_no_difference(-> { Notification.count }) { sync }
    perform_enqueued_jobs
    assert_equal "La taille", subjects(view: "newsletters").first
    assert_empty subjects(view: "mailbox", mailbox_id: @nursery.id)
    assert_equal %w[UNREAD L1], @nursery_gmail.labels("p2")
    assert_equal 1, overview["counts"]["newsletters"]
    put "/api/v1/mail/conversations/#{conversation("p2").id}/read", headers: ORIGIN
    travel 2.minutes
    put "/api/v1/mail/conversations/#{conversation("p2").id}/read", headers: ORIGIN
    assert_equal 0, overview["counts"]["newsletters"]

    get "/api/v1/mail/conversations/#{conversation("p2").id}"
    assert_equal [ 4, [ "Pépinière" ], @me.id ], [ json["newsletter"]["issues"], json["newsletter"]["received_in"], json["newsletter"]["filed"]["by"]["id"] ]
  end

  test "taken back, each issue is where the team had left it" do
    letter("w1", at: 3.days.ago, subject: "Des haies qui nourrissent")
    letter("w2", at: 1.hour.ago)
    sync
    conversation("w2").update!(assignee: @colleague)
    conversation("w1").change_status!("done")
    perform_enqueued_jobs
    file conversation("w2")
    perform_enqueued_jobs
    sync
    assert_equal %w[done to_handle], [ conversation("w1").status, conversation("w2").status ]

    delete "/api/v1/mail/newsletters/#{MailNewsletter.sole.id}", headers: ORIGIN
    assert_response :success
    assert_equal 2, json["restored"]
    perform_enqueued_jobs
    sync
    assert_equal [ "Planter en hiver" ], subjects(view: "mailbox", mailbox_id: @wallonie.id)
    assert_equal @colleague, conversation("w2").assignee
    assert_equal [ %w[UNREAD], %w[UNREAD INBOX] ], [ @gmail.labels("w1"), @gmail.labels("w2") ]
  end

  test "an issue received in two mailboxes is shown once, with its comments" do
    letter("w1", at: 2.hours.ago)
    letter("p1", box: @nursery_gmail, at: 1.hour.ago)
    sync
    conversation("p1").comments.create!(creator: @colleague, body: "À essayer")
    file conversation("w1")
    assert_equal [ conversation("p1").id ], ids(view: "newsletters")
    assert_equal [ conversation("p1").id ], ids(view: "newsletters", commented: 1)
    get "/api/v1/mail/conversations/#{conversation("p1").id}"
    assert_equal [ [ "Wallonie", "Pépinière" ], 1 ], [ json["newsletter"]["received_in"], json["newsletter"]["issues"] ]

    # And so does the next one.
    letter("w2", at: 1.minute.ago, subject: "La taille")
    letter("p2", box: @nursery_gmail, at: Time.current, subject: "La taille")
    sync
    assert_equal 2, ids(view: "newsletters").size
    # The one shown goes to the trash in Gmail: the other takes its place.
    shown = [ conversation("w2"), conversation("p2") ].find { |c| c.issue_of_id.nil? }
    (shown.mailbox == @wallonie ? @gmail : @nursery_gmail).add_labels(shown.gmail_thread_id, "TRASH")
    sync
    assert_equal 2, ids(view: "newsletters").size
    assert_not_includes ids(view: "newsletters"), shown.id
  end

  test "someone who writes in person brings the conversation back" do
    letter("w1", at: 1.day.ago)
    sync
    file conversation("w1")
    perform_enqueued_jobs
    @gmail.deliver(thread: "w1", from: "Semisto <wallonie@exemple.org>", to: "jeanne@haies.exemple.org", labels: %w[SENT], text: "Bravo !", at: 2.hours.ago)
    sync
    assert conversation("w1").newsletter
    @gmail.deliver(thread: "w1", from: "Jeanne <jeanne@haies.exemple.org>", text: "Merci ! On se voit ?", at: 1.hour.ago)
    sync
    perform_enqueued_jobs
    assert_nil conversation("w1").newsletter
    assert_equal [ "Planter en hiver" ], subjects(view: "mailbox", mailbox_id: @wallonie.id)
    assert_equal %w[UNREAD INBOX], @gmail.labels("w1")
  end

  test "without a list, the sender's address tells it" do
    @gmail.deliver(thread: "a", from: "Graines libres <lettre@graines.exemple.org>", subject: "Les bourses", at: 2.days.ago)
    @gmail.deliver(thread: "b", from: "Graines libres <lettre@graines.exemple.org>", subject: "Sans frigo", at: 1.day.ago)
    sync
    get "/api/v1/mail/conversations/#{conversation("a").id}/newsletter"
    assert_equal [ "sender", "lettre@graines.exemple.org", 2 ], json["newsletter"].values_at("by", "sender", "issues")
    file conversation("a")
    assert_equal 2, ids(view: "newsletters").size
  end

  test "a sender who names a new list each time is recognised all the same" do
    3.times { |i| letter("w#{i}", at: (3 - i).days.ago, subject: "Numéro #{i}", headers: { "List-ID" => "<c#{i}.listes.exemple.org>" }) }
    @gmail.deliver(thread: "person", from: "Jeanne <lettre@haies.exemple.org>", subject: "Se voir ?")
    sync
    file conversation("w1")
    assert_equal 3, ids(view: "newsletters").size
    assert_equal [ "Se voir ?" ], subjects(view: "mailbox", mailbox_id: @wallonie.id)
  end

  test "the filter knows every letter filed" do
    letter("w1", at: 1.day.ago)
    @gmail.deliver(thread: "a", from: "Graines libres <lettre@graines.exemple.org>", subject: "Les bourses", at: 2.days.ago)
    sync
    [ "w1", "a" ].each { |t| file conversation(t) }
    get "/api/v1/mail/newsletters"
    assert_equal [ [ "Graines libres", 1 ], [ "Réseau des haies", 1 ] ], json["newsletters"].map { |n| n.values_at("name", "issues") }
    assert_equal [ "Les bourses" ], subjects(view: "newsletters", newsletter_id: json["newsletters"].first["id"])
  end

  test "what is not a letter is not filed" do
    @gmail.deliver(thread: "ours", from: "Semisto <wallonie@exemple.org>", labels: %w[INBOX])
    @gmail.deliver(thread: "sent", from: "Semisto <wallonie@exemple.org>", to: "helene@ecole.exemple.org", labels: %w[SENT])
    sync
    { "ours" => "ours", "sent" => "not_received" }.each do |thread, code|
      file conversation(thread)
      assert_response :unprocessable_content
      assert_equal code, json["error"]["code"]
    end
    get "/api/v1/mail/conversations/#{conversation("ours").id}/newsletter"
    assert_response :unprocessable_content
  end

  test "another hub's letter is out of reach" do
    other = MailNewsletter.create!(hub: hubs(:catalunya), name: "Autre", list_id: "autre.exemple.org")
    delete "/api/v1/mail/newsletters/#{other.id}", headers: ORIGIN
    assert_response :not_found
  end

  test "a label deleted in Gmail is made again" do
    @wallonie.update!(newsletters_label_id: "gone")
    letter("w1", at: 1.day.ago)
    sync
    file conversation("w1")
    perform_enqueued_jobs
    assert_equal %w[UNREAD L1], @gmail.labels("w1")
    assert_equal "L1", @wallonie.reload.newsletters_label_id
  end

  # ── Leaving the list ────────────────────────────────────────────────────────

  test "one leaves the list by email, from each mailbox" do
    letter("w1", at: 1.day.ago, headers: LIST.merge("List-Unsubscribe" => "<mailto:stop@listes.exemple.org?subject=Stop%2042>, <https://listes.exemple.org/stop>"))
    letter("p1", box: @nursery_gmail, at: 1.day.ago, headers: LIST.merge("List-Unsubscribe" => "<https://listes.exemple.org/stop?p=2>"))
    sync
    file conversation("w1")
    issue = ids(view: "newsletters").sole
    get "/api/v1/mail/conversations/#{issue}"
    assert_equal [ [ "Wallonie", "automatic", nil ], [ "Pépinière", "page", "https://listes.exemple.org/stop?p=2" ] ], json["newsletter"]["unsubscribe"].map(&:values)

    post "/api/v1/mail/newsletters/#{MailNewsletter.sole.id}/unsubscribe", headers: ORIGIN
    assert_response :success
    assert_equal [ [ "Wallonie" ], [ { "mailbox" => "Pépinière", "url" => "https://listes.exemple.org/stop?p=2" } ] ], json.values_at("left", "pages")
    assert_equal [ "stop@listes.exemple.org", "Stop 42" ], [ @gmail.sent.sole.to.first, @gmail.sent.sole.subject ]
    get "/api/v1/mail/conversations/#{issue}"
    assert_equal @me.id, json["newsletter"]["unsubscribed"]["by"]["id"]
  end

  test "in one request, only ever to a public server" do
    letter("w1", at: 1.day.ago, headers: LIST.merge("List-Unsubscribe" => "<https://listes.exemple.org/stop>", "List-Unsubscribe-Post" => "List-Unsubscribe=One-Click"))
    sync
    file conversation("w1")
    path = "/api/v1/mail/newsletters/#{MailNewsletter.sole.id}/unsubscribe"

    asked = []
    server = ->(uri, address) { asked << [ uri.to_s, address ] and Net::HTTPOK.new("1.1", "200", "OK") }
    stub_singleton(Mailboxes::OneClick, :ask, server) do
      %w[127.0.0.1 10.0.0.4 169.254.169.254 ::1 ::ffff:10.0.0.4 fd00::1 100.64.0.1].each do |address|
        Mailboxes::OneClick.resolver = ->(_) { [ address ] }
        post path, headers: ORIGIN
        assert_response :bad_gateway, address
      end
      assert_empty asked
      assert_nil MailNewsletter.sole.unsubscribed_at

      Mailboxes::OneClick.resolver = ->(_) { [ "93.184.215.14" ] }
      post path, headers: ORIGIN
      assert_response :success
      assert_equal [ [ "https://listes.exemple.org/stop", "93.184.215.14" ] ], asked
    end
  end

  test "an email imported before says it when it is filed" do
    letter("w1", at: 1.day.ago, headers: LIST.merge("List-Unsubscribe" => "<mailto:stop@listes.exemple.org>"))
    sync
    MailMessage.update_all(unsubscribe: nil)
    file conversation("w1")
    perform_enqueued_jobs
    assert_equal({ "mailto" => "mailto:stop@listes.exemple.org" }, MailMessage.sole.unsubscribe)
  end

  private

  def letter(id, at:, box: @gmail, subject: "Planter en hiver", headers: LIST)
    box.deliver(id: id, thread: id, from: "Réseau des haies <lettre@haies.exemple.org>", subject: subject, text: "Tant qu'il ne gèle pas", at: at, headers: headers)
  end

  def sync = [ @wallonie, @nursery ].each { |m| Mailboxes::HistorySync.new(m.reload).call }
  def conversation(thread) = MailConversation.find_by!(gmail_thread_id: thread)
  def file(conversation) = post("/api/v1/mail/conversations/#{conversation.id}/newsletter", headers: ORIGIN)
  def json = response.parsed_body

  def list(**params)
    get "/api/v1/mail/conversations", params: params
    json["conversations"]
  end

  def subjects(**params) = list(**params).map { |c| c["subject"] }
  def ids(**params) = list(**params).map { |c| c["id"] }

  def overview
    get "/api/v1/mail"
    json["mail"]
  end
end
