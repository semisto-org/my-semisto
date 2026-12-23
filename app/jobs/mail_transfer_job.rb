# Moves a conversation's emails from one Gmail mailbox to the other, or an email
# that still arrived in the mailbox it left (`thread_id`). One at a time per
# mailbox: moving a hundred conversations never spends the quota of the team.
class MailTransferJob < ApplicationJob
  BUSY = 1.minute

  limits_concurrency to: 1, key: ->(transfer, *) { transfer.from_mailbox_id }, duration: 10.minutes

  discard_on ActiveJob::DeserializationError
  retry_on Mailboxes::ApiError, wait: :polynomially_longer, attempts: 6 do |job, error|
    job.arguments.first.give_up!
    Rails.error.report(error, handled: true, context: { source: "MailTransferJob", transfer: job.arguments.first.id })
  end

  def perform(transfer, thread_id = transfer.from_thread_id)
    return transfer.catch_up!(thread_id) unless transfer.begin!

    # It is leaving again, for a third mailbox: once it has arrived.
    return self.class.set(wait: BUSY).perform_later(transfer, thread_id) if transfer.done? && transfer.mail_conversation.moving?

    Mailboxes::Carrying.new(transfer).call(thread_id)
  rescue Mailboxes::ApiError => e
    raise unless e.final?

    transfer.give_up!
    Rails.error.report(e, handled: true, context: { source: "MailTransferJob", transfer: transfer.id })
  end
end
