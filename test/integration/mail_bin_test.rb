require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# Delete, report as spam, and find it again (2026-12-26). Fictional people, fake Gmail.
class MailBinTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @colleague = users(:two)
    [ @me, @colleague ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      grant_mail(u) unless InterfaceGrant.exists?(user: u, hub: @hub, interface: "mail")
    end
    @wallonie = create_mailbox
    post session_path, params: { email_address: @me.email_address, password: "password" }
    post switch_hub_path(@hub)
    @first = @gmail.deliver(thread: "t", subject: "Une offre", html: "<p>Une <a href=\"https://piege.exemple.org\">offre</a></p>", at: 2.hours.ago, attachments: [ { filename: "offre.pdf" } ])
    @last = @gmail.deliver(thread: "t", text: "Encore une", at: 1.hour.ago)
    sync
    @conversation = @wallonie.conversations.sole
  end

  test "deleted: out of the lists at once, in Gmail's trash a few seconds later, and back as it was" do
    @conversation.assign!(@colleague, by: @me)
    @conversation.change_status!("waiting", waiting_until: 3.days.from_now.to_date)
    throw_away
    assert_response :success
    assert_equal [ "trash", @me.id ], json["conversation"]["bin"].then { |b| [ b["as"], b["by"]["id"] ] }
    assert_empty Notification.where(mail_conversation: @conversation)
    assert_empty listed("mailbox", mailbox_id: @wallonie.id, status: "waiting")
    assert_empty listed("search", q: "offre")
    assert_equal [ @conversation.id ], listed("bin")
    assert_empty listed("bin", spam: 1)
    assert_not trashed?(@last), "Gmail follows a moment later"

    perform_enqueued_jobs
    assert trashed?(@first) && trashed?(@last)
    sync
    assert_equal [ "trash", @me ], [ @conversation.reload.bin, @conversation.binned_by ]
    get "/api/v1/mail/conversations/#{@conversation.id}"
    assert_equal [ 2, 1 ], [ json["messages"].size, json["messages"].first["attachments"].size ]
    put "/api/v1/mail/conversations/#{@conversation.id}/presence", params: { writing: false }, headers: ORIGIN, as: :json
    assert_response :ok
    delete "/api/v1/mail/conversations/#{@conversation.id}/presence", headers: ORIGIN
    assert_response :no_content
    get "/api/v1/mail/attachments/#{MailAttachment.sole.id}"
    assert_response :success

    restore
    assert_response :success
    assert_nil json["conversation"]["bin"]
    assert_equal [ "waiting", @colleague.id ], json["conversation"].then { |c| [ c["status"], c["assignee"]["id"] ] }
    get "/api/v1/mail/conversations/#{@conversation.id}"
    assert_equal 2, json["messages"].size
    perform_enqueued_jobs
    assert_equal [ [ false, true ] ], [ @first, @last ].map { |id| [ trashed?(id), @gmail.labels(id).include?("INBOX") ] }.uniq
    sync
    assert_equal [ false, "waiting", nil ], @conversation.reload.then { |c| [ c.hidden, c.status, c.gmail_bin ] }
  end

  test "taken back in time, Gmail is never asked; meanwhile the sync changes nothing" do
    throw_away
    @gmail.remove_labels(@last, "INBOX")
    sync
    assert @conversation.reload.hidden
    restore
    @gmail.posts.clear
    perform_enqueued_jobs
    assert_empty @gmail.posts
    assert_not @conversation.reload.hidden
  end

  test "someone writes before Gmail has followed: nothing goes to the trash" do
    throw_away
    @gmail.deliver(thread: "t", text: "Une vraie question")
    perform_enqueued_jobs
    assert_not trashed?(@last)
    assert_equal [ nil, false, "to_handle", 3 ], @conversation.reload.then { |c| [ c.bin, c.hidden, c.status, c.messages_count ] }
  end

  test "someone writes in a conversation of the trash: it comes back with the new email" do
    throw_away
    perform_enqueued_jobs
    @gmail.deliver(thread: "t", text: "Une vraie question")
    sync
    assert_equal [ nil, nil, false, "to_handle", 1 ], @conversation.reload.then { |c| [ c.bin, c.gmail_bin, c.hidden, c.status, c.messages_count ] }
  end

  test "a spam is read in plain text, without its files" do
    throw_away as: "spam"
    perform_enqueued_jobs
    assert_equal [ true, false ], [ "SPAM", "INBOX" ].map { |l| @gmail.labels(@last).include?(l) }
    assert_equal [ @conversation.id ], listed("bin", spam: 1)
    get "/api/v1/mail/conversations/#{@conversation.id}"
    email = json["messages"].first
    assert_equal [ [], [ "text", "quoted" ] ], [ email["attachments"], email["body"].keys ]
    get "/api/v1/mail/attachments/#{MailAttachment.sole.id}"
    assert_response :not_found

    restore
    perform_enqueued_jobs
    assert_equal [ false, true ], [ "SPAM", "INBOX" ].map { |l| @gmail.labels(@last).include?(l) }
  end

  test "what Gmail throws away or takes for spam is there too, until it is erased" do
    @gmail.remove_labels(@first, "INBOX") && @gmail.remove_labels(@last, "INBOX")
    @gmail.add_labels(@first, "TRASH") && @gmail.add_labels(@last, "TRASH")
    spam = @gmail.deliver(thread: "s", subject: "Gagnez gros", labels: %w[SPAM])
    sync
    assert_equal [ @conversation.id ], listed("bin")
    assert_nil json["conversations"].sole["bin"]["by"]
    caught = listed("bin", spam: 1).sole
    assert_equal "Gagnez gros", json["conversations"].sole["subject"]
    assert_empty listed("search", q: "gagnez")

    @conversation.update!(binned_at: 31.days.ago)
    assert_empty listed("bin")
    [ @first, @last, spam ].each { |id| @gmail.purge(id) }
    sync
    assert_empty MailConversation.where(id: [ @conversation.id, caught ])
  end

  test "Gmail refuses for good: the lists say what is true there" do
    throw_away
    @gmail.define_singleton_method(:post) { |*, **| raise Mailboxes::ApiError.new("503", http_status: 503) }
    7.times { perform_enqueued_jobs }
    assert_equal [ nil, false ], @conversation.reload.then { |c| [ c.bin, c.hidden ] }
  end

  test "several at once, and back" do
    @gmail.deliver(thread: "u", from: "Odile <odile@exemple.org>")
    sync
    ids = @wallonie.conversations.order(:id).ids
    batch conversation_ids: ids, bin: "trash"
    assert_equal ids, json["done"]
    assert_equal ids.sort, listed("bin").sort
    batch conversation_ids: ids, restore: true
    assert_equal ids, json["done"]
    assert_empty listed("bin")
    batch conversation_ids: ids, bin: "elsewhere"
    assert_response :unprocessable_content
  end

  test "an issue received in two mailboxes goes with its twin" do
    twin = @wallonie.conversations.create!(gmail_thread_id: "twin", issue_of: @conversation, last_message_at: 1.hour.ago)
    throw_away
    assert_equal "trash", twin.reload.bin
    assert_equal [ @conversation.id ], listed("bin")
    restore
    assert_nil twin.reload.bin
  end

  test "refused while an email is to leave, in someone else's name, and to a token" do
    @conversation.deliveries.create!(mailbox: @wallonie, author: @me, status: "scheduled", send_at: 1.day.from_now, subject: "Re: Une offre", body_text: "Merci", to_people: [ { "email" => "helene@ecole.exemple.org" } ])
    throw_away
    assert_equal [ 422, "email_scheduled" ], [ response.status, json["error"]["code"] ]
    @conversation.deliveries.destroy_all
    @conversation.update!(gmail_thread_id: nil)
    throw_away
    assert_equal [ 409, "being_moved" ], [ response.status, json["error"]["code"] ]
    @conversation.update!(gmail_thread_id: "t")
    post "/api/v1/mail/conversations/#{@conversation.id}/bin", headers: { "Origin" => "https://ailleurs.exemple.org" }
    assert_response :forbidden
    assert_nil @conversation.reload.bin
  end

  test "the trash of someone's own mailbox is theirs alone" do
    @wallonie.update!(owner: @colleague)
    @conversation.bin!("trash", by: @colleague)
    assert_empty listed("bin")
    get "/api/v1/mail/conversations/#{@conversation.id}"
    assert_response :not_found
    restore
    assert_response :not_found
  end

  test "a notification still leads to it" do
    throw_away
    get "/ouvrir/mail/#{@conversation.id}"
    assert_redirected_to MailNotice.screen_path(@conversation)
  end

  private

  def sync = Mailboxes::HistorySync.new(@wallonie.reload).call
  def json = response.parsed_body
  def trashed?(id) = @gmail.labels(id).include?("TRASH")
  def throw_away(**params) = post("/api/v1/mail/conversations/#{@conversation.id}/bin", params: params, headers: ORIGIN, as: :json)
  def restore = delete("/api/v1/mail/conversations/#{@conversation.id}/bin", headers: ORIGIN)
  def batch(**params) = post("/api/v1/mail/batch", params: params, headers: ORIGIN, as: :json)

  def listed(view, **params)
    get "/api/v1/mail/conversations", params: { view: view, **params }
    json["conversations"].map { |c| c["id"] }
  end
end
