# Every night: the emails that left (they are in Gmail, files included) or were
# taken back, what was thrown away and still stands in Gmail, and the people who are no longer looking.
class MailCleanupJob < ApplicationJob
  def perform
    MailDelivery.finished.where(updated_at: ..MailDelivery::KEPT.ago).find_each(&:destroy!)
    MailDraftJob.recover
    MailBinJob.recover
    MailPresence.where(seen_at: ..1.day.ago).delete_all
  end
end
