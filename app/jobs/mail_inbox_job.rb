# Puts a conversation's Gmail thread where the team decided: archived when
# « Traité », in the inbox otherwise. Reads the state at the moment it runs, so
# two quick changes of mind end in the right place.
class MailInboxJob < ApplicationJob
  discard_on ActiveJob::DeserializationError
  retry_on Mailboxes::ApiError, wait: :polynomially_longer, attempts: 6 do |_job, error|
    Rails.error.report(error, handled: true, context: { source: "MailInboxJob" })
  end

  def perform(conversation)
    mailbox = conversation.mailbox
    inbox = conversation.belongs_in_inbox?
    return if !mailbox.active? || conversation.hidden || conversation.moving? || conversation.in_inbox == inbox

    mailbox.gmail.move_thread(conversation.gmail_thread_id, inbox: inbox)
    # Known at once: the next sync then sees nothing new in it.
    conversation.update_columns(in_inbox: inbox)
  rescue Mailboxes::ApiError => e
    return if e.not_found?
    raise unless e.access_lost?

    mailbox.access_lost!(e.message)
  end
end
