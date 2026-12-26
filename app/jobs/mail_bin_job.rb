# Puts a conversation's Gmail thread where the team decided: in the trash, among
# the spam, or back in the mailbox. Reads the state when it runs, so a change of
# mind in time costs nothing.
class MailBinJob < ApplicationJob
  # The time to take it back.
  GRACE = 10.seconds

  discard_on ActiveJob::DeserializationError
  retry_on Mailboxes::ApiError, wait: :polynomially_longer, attempts: 6 do |job, error|
    job.arguments.first.bin_as_gmail!
    Rails.error.report(error, handled: true, context: { source: "MailBinJob" })
  end

  # What Google's silence or a cut access left undone.
  def self.recover
    MailConversation.bin_unsettled.joins(:mailbox).merge(Mailbox.where(status: "active")).where(updated_at: ..1.hour.ago).find_each { |c| perform_later(c) }
  end

  def perform(conversation)
    mailbox = conversation.mailbox
    return if conversation.bin_settled? || conversation.moving? || !mailbox.active?

    # Someone may have just written: their email does not go to the trash unseen.
    if conversation.bin
      Mailboxes::ThreadSync.new(mailbox).call(conversation.gmail_thread_id)
      conversation = MailConversation.find_by(id: conversation.id)
      return if conversation.nil? || conversation.bin_settled?
    end

    bin = conversation.bin
    inbox = bin.nil? && conversation.belongs_in_inbox?
    move(mailbox.gmail, conversation.gmail_thread_id, bin, inbox)
    conversation.in_gmail_bin!(bin, in_inbox: inbox)
    # Decided otherwise while Gmail was answering.
    self.class.perform_later(conversation) unless conversation.reload.bin_settled?
  rescue Mailboxes::ApiError => e
    return Mailboxes::ThreadSync.new(mailbox).call(conversation.gmail_thread_id) if e.not_found?
    raise unless e.access_lost?

    mailbox.access_lost!(e.message)
  end

  private

  def move(gmail, thread, bin, inbox)
    case bin
    when "trash" then gmail.trash_thread(thread)
    when "spam" then gmail.report_spam(thread)
    else gmail.restore_thread(thread, inbox: inbox)
    end
  end
end
