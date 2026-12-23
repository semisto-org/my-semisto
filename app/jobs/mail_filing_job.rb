# Follows in Gmail what was filed under « Newsletters » in one mailbox: the
# issues are archived under a label of that name, those that were taken out come
# back where the team had left them. Reads the state at the moment it runs.
class MailFilingJob < MailboxJob
  limits_concurrency to: 1, key: ->(mailbox) { mailbox.id }, duration: 10.minutes

  private

  def work(mailbox) = Mailboxes::Filing.new(mailbox).call
end
