require "test_helper"
require_relative "../test_helpers/mail_space_test_helper"

# Google asks a mailbox to slow down (2026-12-26): what was asked again every
# minute kept it refusing for a whole day. Fictional people, fake Gmail.
class MailGoogleLimitsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include MailSpaceTestHelper

  setup { @mailbox = create_mailbox(drafts_synced_at: Time.current, invitations_read_at: Time.current, synced_at: Time.current) }

  def refusal(after = 15.minutes) = Mailboxes::ApiError.new("429 User-rate limit exceeded.  Retry after #{after.from_now.utc.iso8601(3)}", code: "rateLimitExceeded", http_status: 429)
  def quota = Mailboxes::ApiError.new("403 Quota exceeded for quota metric 'Total Query Cost'", code: "rateLimitExceeded", http_status: 403)
  def sync = MailboxSyncJob.perform_now(@mailbox)
  def threads_read = @gmail.requests.grep(%r{\Athreads/})
  def receive(count, **options) = count.times { |i| @gmail.deliver(thread: "t#{i}", **options) }

  test "Google's time is respected: nothing is asked before it, then everything comes" do
    freeze_time
    receive(1)
    @gmail.refusals = { nil => refusal }
    assert_no_enqueued_jobs { sync }
    assert_equal 15.minutes.from_now, @mailbox.reload.paused_until

    @gmail.requests.clear
    travel 10.minutes
    sync
    assert_empty @gmail.requests

    @gmail.refusals = nil
    travel 5.minutes + 1.second
    sync
    assert_equal 1, @mailbox.conversations.count
    assert_nil @mailbox.reload.last_error
  end

  test "a spent minute waits for the next one, and no time given lasts more than an hour" do
    freeze_time
    @gmail.refusals = { nil => quota }
    sync
    assert_equal 1.minute.from_now, @mailbox.reload.paused_until

    travel 2.minutes
    @gmail.refusals = { nil => refusal(1.day) }
    sync
    assert_equal 1.hour.from_now, @mailbox.reload.paused_until
  end

  test "someone who may not read is not someone in a hurry" do
    @gmail.refusals = { nil => Mailboxes::ApiError.new("403 Delegation denied", code: "forbidden", http_status: 403) }
    assert_enqueued_with(job: MailboxSyncJob) { sync }
    assert_nil @mailbox.reload.paused_until
  end

  test "a big clean-up is looked at over several minutes, the latest first" do
    receive(70)
    sync
    assert_equal 30, threads_read.size
    assert_equal "threads/t69", threads_read.first
    assert @mailbox.reload.paused?

    2.times do
      travel 1.minute
      sync
    end
    assert_equal 70, @mailbox.conversations.count
    assert_empty @mailbox.reload.pending_threads
    assert_equal 70, threads_read.size
    assert_not @mailbox.paused?
  end

  test "a refusal in the middle loses nothing, and does not start again" do
    receive(5)
    @gmail.refusals = { "threads/t2" => quota }
    sync
    assert_equal 2, @mailbox.conversations.count
    @gmail.refusals = nil
    @gmail.deliver(thread: "later")
    @gmail.requests.clear
    travel 2.minutes
    sync
    assert_equal 6, @mailbox.conversations.count
    assert_equal 4, threads_read.size
  end

  test "what Gmail erases and we never had costs nothing" do
    receive(3)
    @mailbox.update!(history_id: @gmail.get("#{FakeGmail::API}/profile", bearer: "x")["historyId"])
    %w[m1 m2 m3].each { |id| @gmail.purge(id) }
    sync
    assert_empty threads_read
  end

  test "the history of a mailbox resumes when Google allows it, once" do
    freeze_time
    receive(3)
    @mailbox.update!(import_finished_at: nil, import_started_at: Time.current, import_touched_at: Time.current)
    @gmail.refusals = { nil => refusal }
    assert_enqueued_with(job: MailboxImportJob, at: 15.minutes.from_now) { MailboxImportJob.perform_now(@mailbox) }

    travel 15.minutes + 1.second
    assert_no_enqueued_jobs(only: MailboxImportJob) { MailboxesSyncJob.perform_now }
    @gmail.refusals = nil
    MailboxImportJob.perform_now(@mailbox)
    assert_equal 3, @mailbox.conversations.count
    assert @mailbox.reload.import_finished?
  end
end
