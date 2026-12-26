require "test_helper"
require_relative "../../test_helpers/mail_space_test_helper"

# The Mail space keeps up with Gmail (2026-12-23): what arrives, what leaves and
# what people do in Gmail decide the status the team sees. Fictional people.
class MailboxesSyncTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  setup { @mailbox = create_mailbox }

  def sync = Mailboxes::HistorySync.new(@mailbox.reload).call
  def conversation(thread = "t1") = @mailbox.conversations.find_by(gmail_thread_id: thread)

  test "a new email waits for someone, with who wrote, what about and when" do
    @gmail.deliver(thread: "t1", subject: "Une forêt comestible", text: "Nous sommes une école & un jardin", at: 5.minutes.ago)
    sync

    c = conversation
    assert c.to_handle?
    assert_equal [ "Hélène Marchal", "helene@ecole.exemple.org", "Une forêt comestible", "Nous sommes une école & un jardin", 1 ],
                 [ c.correspondent_name, c.correspondent_email, c.subject, c.snippet, c.messages_count ]
    assert_in_delta 5.minutes.ago, c.last_inbound_at, 2
    assert_nil c.last_outbound_at
    message = c.messages.sole
    assert_not message.outgoing
    assert_equal "Nous sommes une école & un jardin", message.body_text
    assert_equal "<m1@exemple.org>", message.message_id_header
  end

  test "nothing new costs one request" do
    @gmail.deliver(thread: "t1")
    sync
    @gmail.requests.clear
    assert_equal 0, sync
    assert_equal [ "history" ], @gmail.requests
  end

  test "a reply from Gmail closes the conversation, and the person writing again reopens it" do
    @gmail.deliver(thread: "t1", at: 3.hours.ago)
    sync
    @gmail.deliver(thread: "t1", from: @mailbox.email_address, to: "helene@ecole.exemple.org", labels: %w[SENT], at: 2.hours.ago)
    sync
    assert conversation.done?
    assert_equal "Hélène Marchal", conversation.correspondent_name, "still the person outside"

    @gmail.deliver(thread: "t1", at: 1.hour.ago)
    sync
    assert conversation.to_handle?
    assert_equal 3, conversation.messages_count
  end

  test "an answer to a waiting conversation brings it back" do
    @gmail.deliver(thread: "t1", at: 3.hours.ago)
    sync
    conversation.update!(status: "waiting", waiting_until: 3.days.from_now)
    @gmail.deliver(thread: "t1", at: 1.hour.ago)
    sync
    assert conversation.to_handle?
    assert_nil conversation.waiting_until
  end

  test "archiving in Gmail means done, back to the inbox means to handle" do
    @gmail.deliver(thread: "t1")
    sync
    @gmail.archive("t1")
    sync
    assert conversation.done?
    @gmail.add_labels("m1", "INBOX")
    sync
    assert conversation.to_handle?
  end

  test "a conversation done here stays done while its email is still in the inbox" do
    @gmail.deliver(thread: "t1")
    sync
    conversation.update!(status: "done")
    @gmail.add_labels("m1", "SPAM") && @gmail.remove_labels("m1", "SPAM")
    sync
    assert conversation.done?
  end

  test "trash and spam leave the lists, and come back" do
    @gmail.deliver(thread: "t1")
    sync
    @gmail.remove_labels("m1", "INBOX")
    @gmail.add_labels("m1", "TRASH")
    sync
    assert conversation.hidden?
    @gmail.remove_labels("m1", "TRASH")
    @gmail.add_labels("m1", "INBOX")
    sync
    assert_not conversation.hidden?
    assert conversation.to_handle?
  end

  test "an email erased for good in Gmail leaves the lists too" do
    @gmail.deliver(thread: "t1")
    sync
    @gmail.purge("m1")
    sync
    assert conversation.hidden?
  end

  test "drafts and reading an email bring nothing, a spam goes among the spam" do
    @gmail.deliver(thread: "t1", labels: %w[DRAFT])
    @gmail.deliver(thread: "t2", labels: %w[SPAM])
    sync
    assert_equal [ [ "t2", true, "spam" ] ], @mailbox.conversations.pluck(:gmail_thread_id, :hidden, :bin)

    @gmail.deliver(thread: "t3")
    sync
    @gmail.requests.clear
    @gmail.remove_labels("m3", "UNREAD")
    assert_equal 0, sync, "someone read it in Gmail: nothing to look at"
  end

  test "an email we write first is done, and shows who it is for" do
    @gmail.deliver(thread: "t1", from: @mailbox.email_address, to: "Commune de Valmont <contact@valmont.exemple.org>", labels: %w[SENT])
    sync
    assert conversation.done?
    assert_equal "Commune de Valmont", conversation.correspondent_name
    assert conversation.last_outbound_at
  end

  test "our website's form writes from our own address: it is received, and the person is in Reply-To" do
    @gmail.deliver(thread: "t1", from: @mailbox.email_address, labels: %w[SENT INBOX], headers: { "Reply-To" => "Bastien Roy <bastien@exemple.org>" })
    sync
    assert conversation.to_handle?
    assert_equal "Bastien Roy", conversation.correspondent_name
  end

  test "Gmail forgot its log: recent conversations are looked at again" do
    @mailbox.update!(synced_at: 2.days.ago)
    @gmail.deliver(thread: "old", at: 40.days.ago)
    @gmail.deliver(thread: "t1", at: 1.hour.ago)
    @gmail.history_floor = 1
    assert_equal 1, sync
    assert conversation
    assert_equal "2", @mailbox.reload.history_id
  end

  test "one unreadable email does not stop the others" do
    @gmail.deliver(thread: "t1")
    @gmail.message("m1")["payload"] = "broken"
    @gmail.deliver(thread: "t2")
    sync
    assert conversation("t2")
    assert_equal "2", @mailbox.reload.history_id
  end

  test "the whole history comes page by page; only recent inbox emails wait for someone" do
    @mailbox.update!(import_finished_at: nil)
    (1..30).each { |i| @gmail.deliver(thread: "t#{i}", at: i.days.ago) }
    @gmail.deliver(thread: "t40", at: 40.days.ago)
    @gmail.deliver(thread: "t41", at: 2.days.ago, labels: [])

    assert Mailboxes::Import.new(@mailbox).call, "a page, and more to come"
    assert_equal 25, @mailbox.conversations.count
    assert_not Mailboxes::Import.new(@mailbox.reload).call
    @mailbox.reload
    assert @mailbox.import_finished?
    assert_equal [ 32, 32 ], [ @mailbox.conversations.count, @mailbox.import_count ]
    assert conversation("t29").to_handle?
    assert conversation("t40").done?, "too old to wait for someone"
    assert conversation("t40").in_inbox, "and still in Gmail's inbox: nothing was archived"
    assert conversation("t41").done?, "already archived in Gmail"
  end

  test "the import job chains its pages, and stops with the mailbox" do
    @mailbox.update!(import_finished_at: nil)
    30.times { |i| @gmail.deliver(thread: "t#{i}", at: i.hours.ago) }
    perform_enqueued_jobs { MailboxImportJob.perform_later(@mailbox) }
    assert_equal 30, @mailbox.conversations.count

    @mailbox.update!(status: "disconnected")
    @gmail.requests.clear
    perform_enqueued_jobs { MailboxSyncJob.perform_later(@mailbox) }
    assert_empty @gmail.requests
  end

  test "a dead token stops the mailbox and says so" do
    Rails.cache.clear
    @gmail.dead = true
    perform_enqueued_jobs { MailboxSyncJob.perform_later(@mailbox) }
    assert @mailbox.reload.access_lost?
    assert_no_enqueued_jobs(only: MailboxSyncJob) { MailboxesSyncJob.perform_now }
  end

  test "every minute, each connected mailbox is asked, and a stalled import starts again" do
    @mailbox.update!(import_finished_at: nil, import_touched_at: 1.hour.ago)
    create_mailbox("pending@exemple.org", status: "pending")
    assert_enqueued_jobs(1, only: MailboxSyncJob) { assert_enqueued_jobs(1, only: MailboxImportJob) { MailboxesSyncJob.perform_now } }
    assert_no_enqueued_jobs(only: MailboxImportJob) { MailboxesSyncJob.perform_now }
  end

  test "the search index ignores accents and case, and holds people and files" do
    @gmail.deliver(thread: "t1", subject: "Forêt", text: "Une ÉCOLE", attachments: [ { filename: "Plan-de-la-cour.pdf" } ])
    sync
    found = ->(q) { MailMessage.where("search_vector @@ to_tsquery('simple', ?)", q).exists? }
    assert found.call("foret & ecole & helene & marchal & cour")
    assert_not found.call("verger")
  end

  test "the token is unreadable in the database and in the logs" do
    assert_not_includes @mailbox.encrypted_refresh_token, "fake"
    assert_equal "1//fake", @mailbox.refresh_token
    assert_not_includes @mailbox.inspect, @mailbox.encrypted_refresh_token
  end
end
