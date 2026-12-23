# One page of a mailbox's history, then the next in a new job: the rest of the
# app gets its turn in between, and a deploy loses one page at most. One import
# at a time for the whole app: three at once would take every worker.
class MailboxImportJob < MailboxJob
  limits_concurrency to: 1, key: "mailbox-import", duration: 10.minutes

  private

  def work(mailbox)
    return if mailbox.import_finished?

    self.class.perform_later(mailbox) if Mailboxes::Import.new(mailbox).call
  end
end
