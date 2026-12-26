# What the two mailbox jobs share: Google's temporary refusals are retried, a
# dead token stops the mailbox until someone reconnects it.
class MailboxJob < ApplicationJob
  # A pause is ordinary, unless the mailbox no longer follows.
  LATE = 1.hour

  discard_on ActiveJob::DeserializationError
  retry_on Mailboxes::ApiError, wait: :polynomially_longer, attempts: 6 do |job, error|
    job.arguments.first.update_columns(last_error: error.message.truncate(200))
    Rails.error.report(error, handled: true, context: { source: job.class.name, mailbox: job.arguments.first.id })
  end

  def perform(mailbox)
    return unless mailbox.reload.active?

    return resume(mailbox) if mailbox.paused?

    work(mailbox)
  rescue Mailboxes::ApiError => e
    if e.access_lost? then mailbox.access_lost!(e.message)
    elsif e.slow_down? then slow_down(mailbox, e)
    else raise
    end
  end

  private

  def slow_down(mailbox, error)
    mailbox.pause!(error)
    Rails.error.report(error, handled: true, context: { source: self.class.name, mailbox: mailbox.id }) if mailbox.synced_at&.before?(LATE.ago)
    resume(mailbox)
  end

  # The same work, once the mailbox may be read again.
  def resume(mailbox) = self.class.set(wait_until: mailbox.paused_until).perform_later(mailbox)
end
