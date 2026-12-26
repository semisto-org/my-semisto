# One page of a mailbox's history, then the next in a new job: the rest of the
# app gets its turn in between, and a deploy loses one page at most. One import
# at a time for the whole app: three at once would take every worker.
class MailboxImportJob < MailboxJob
  limits_concurrency to: 1, key: "mailbox-import", duration: 10.minutes

  # Google gives each mailbox 6,000 units a minute, and a whole conversation
  # costs 120. A page every 40 seconds leaves a third of them to the team, whose
  # answers would otherwise be refused while the old emails arrive.
  PACE = 40.seconds

  private

  def work(mailbox)
    return if mailbox.import_finished?

    self.class.set(wait: PACE).perform_later(mailbox) if Mailboxes::Import.new(mailbox).call
  end

  # Not stalled, only waiting: `MailboxesSyncJob` must not start a second one.
  def resume(mailbox)
    mailbox.update_columns(import_touched_at: mailbox.paused_until)
    super
  end
end
