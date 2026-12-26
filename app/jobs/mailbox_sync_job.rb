# Reads what changed in one mailbox. Asked every minute (`MailboxesSyncJob`) and
# by the Mail space while it is open.
class MailboxSyncJob < MailboxJob
  limits_concurrency to: 1, key: ->(mailbox) { mailbox.id }, duration: 10.minutes, on_conflict: :discard

  private

  def work(mailbox) = Mailboxes::HistorySync.new(mailbox).call

  # The next minute asks again anyway.
  def resume(_mailbox) = nil
end
