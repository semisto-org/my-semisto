# Brings Gmail in line with ONE draft: what was written here goes into its twin
# there, what was thrown away leaves both. A twin that someone changed in Gmail
# meanwhile is never overwritten nor erased.
class MailDraftJob < ApplicationJob
  limits_concurrency to: 1, key: ->(draft) { draft.id }, duration: 5.minutes
  discard_on ActiveJob::DeserializationError
  retry_on Mailboxes::ApiError, wait: :polynomially_longer, attempts: 6 do |job, error|
    Rails.error.report(error, handled: true, context: { source: "MailDraftJob", draft: job.arguments.first.id })
  end

  # Those whose job was lost, or whose mailbox was shut. Every night.
  LATE = 1.hour

  def self.recover = MailDraft.where(discarded_at: ..LATE.ago).find_each { |draft| perform_later(draft) }

  def perform(draft)
    draft.reload
    return draft.destroy! if draft.discarded_at && !draft.gmail?
    return unless draft.gmail? && (draft.discarded_at || draft.ahead?)
    return unless draft.gmail_mailbox.active?

    draft.discarded_at ? erase(draft) : write(draft)
  rescue Mailboxes::ApiError => e
    raise unless e.access_lost?

    draft.gmail_mailbox.access_lost!(e.message)
  end

  private

  def erase(draft)
    draft.gmail_mailbox.gmail.delete_draft(draft.gmail_draft_id) if same?(draft)
    draft.destroy!
  end

  def write(draft)
    return draft.part_from_gmail! unless same?(draft)
    # Its conversation has gone to another mailbox: the twin stays as it was.
    return unless draft.mailbox == draft.gmail_mailbox

    version = draft.version
    message = Mailboxes::OutgoingEmail.new(draft, sender_name: draft.mailbox.gmail.sender_name).to_s
    answer = draft.gmail_mailbox.gmail.update_draft(draft.gmail_draft_id, message, thread_id: draft.mail_conversation&.gmail_thread_id)
    draft.update_columns(gmail_message_id: answer.dig("message", "id"), gmail_version: version)
  end

  # Gmail gives a draft another email each time it is written.
  def same?(draft) = draft.gmail_mailbox.gmail.draft(draft.gmail_draft_id, format: "minimal")&.dig("message", "id") == draft.gmail_message_id
end
