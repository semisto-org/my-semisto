# What the two mailbox jobs share: Google's temporary refusals are retried, a
# dead token stops the mailbox until someone reconnects it.
class MailboxJob < ApplicationJob
  discard_on ActiveJob::DeserializationError
  retry_on Mailboxes::ApiError, wait: :polynomially_longer, attempts: 6 do |job, error|
    job.arguments.first.update_columns(last_error: error.message.truncate(200))
    Rails.error.report(error, handled: true, context: { source: job.class.name, mailbox: job.arguments.first.id })
  end

  def perform(mailbox)
    return unless mailbox.reload.active?

    work(mailbox)
  rescue Mailboxes::ApiError => e
    raise unless e.access_lost?

    mailbox.access_lost!(e.message)
  end
end
