# Every minute: asks each connected mailbox for its changes, and picks up an
# import that stopped (a deploy in the middle of a page).
class MailboxesSyncJob < ApplicationJob
  STALLED = 15.minutes

  def perform
    return unless Mailboxes::Config.available?

    MailDeliveryJob.recover
    Mailbox.active.in_use.find_each do |mailbox|
      MailboxSyncJob.perform_later(mailbox)
      next if mailbox.import_finished? || mailbox.import_touched_at&.after?(STALLED.ago)

      mailbox.update_columns(import_touched_at: Time.current)
      MailboxImportJob.perform_later(mailbox)
    end
  end
end
