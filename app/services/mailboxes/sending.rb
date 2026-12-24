module Mailboxes
  # Sends ONE delivery, and never twice: Google is asked once, and whatever is
  # not a clear yes is shown to the team instead of being tried again.
  #
  #   1. Gmail is read once more. Someone wrote in the conversation meanwhile, or
  #      a colleague answered from Gmail: the email is held.
  #   2. The email leaves.
  #   3. The conversation takes it in, with its author and its new status.
  class Sending
    def initialize(delivery)
      @delivery = delivery
      @mailbox = delivery.mailbox
    end

    def call
      send_out if @delivery.claim!
      file if @delivery.sent? && @delivery.filed_at.nil?
    end

    private

    def send_out
      asked = false
      return stop("access_lost") unless @mailbox.active?
      return stop("original_gone") if @delivery.forwards_id && @delivery.forwards.nil?
      return if moved_on?

      message = OutgoingEmail.new(@delivery, sender_name: sender_name).to_s
      asked = true
      answer = begin
        @mailbox.gmail.send_message(message, thread_id: @delivery.mail_conversation&.gmail_thread_id)
      rescue ApiError => e
        return refused(e)
      end
      @delivery.update!(status: "sent", gmail_id: answer.fetch("id"), gmail_thread_id: answer.fetch("threadId"))
    rescue ApiError => e
      # Before the email left.
      @mailbox.access_lost!(e.message) if e.access_lost?
      stop(e.access_lost? ? "access_lost" : "not_sent")
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { source: "Mailboxes::Sending", delivery: @delivery.id })
      stop(asked ? "unsure" : "not_sent")
    end

    # Google said no: it has not left. No answer, or a breakdown on their side: nobody knows.
    def refused(error)
      if error.access_lost?
        @mailbox.access_lost!(error.message)
        stop("access_lost")
      else
        stop((400..499).cover?(error.http_status) ? "refused" : "unsure")
      end
    end

    def stop(problem)
      @delivery.update!(status: "failed", problem: problem)
      @delivery.not_sent!
    end

    def moved_on?
      conversation = @delivery.mail_conversation
      return false if conversation.nil?

      ThreadSync.new(@mailbox).call(conversation.gmail_thread_id)
      return false if conversation.latest_message == @delivery.last_seen

      @delivery.update!(status: "held")
      @delivery.not_sent!
      true
    end

    def file
      @delivery.mail_draft&.finish!
      conversation = ThreadSync.new(@mailbox).call(@delivery.gmail_thread_id)
      if conversation.nil?
        @delivery.mail_review&.finish!(nil, sender: @delivery.author)
        return @delivery.reload.update!(filed_at: Time.current)
      end

      conversation.messages.where(gmail_id: @delivery.gmail_id).update_all(author_id: @delivery.author_id, forwards_id: @delivery.forwards&.id)
      # Whoever answers takes it: the reply that comes back finds someone.
      conversation.update!(assignee: @delivery.in_charge) if conversation.assignee.nil? && !conversation.personal?
      conversation.change_status!(@delivery.then_status, waiting_until: @delivery.waiting_until)
      conversation.read_by!(@delivery.author) if @delivery.author
      @delivery.mail_review&.finish!(conversation, sender: @delivery.author)
      @delivery.reload.update!(mail_conversation: conversation, filed_at: Time.current)
    end

    # The name people already see on this mailbox's emails.
    def sender_name
      Rails.cache.fetch("mailboxes/#{@mailbox.id}/sender_name", expires_in: 1.day) { @mailbox.gmail.sender_name.to_s }.presence
    rescue ApiError => e
      raise if e.access_lost?

      nil
    end
  end
end
