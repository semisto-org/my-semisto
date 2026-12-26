module Mailboxes
  # Places the emails of a conversation in another mailbox, as they are (sender,
  # date, files), without sending anything; those of the first mailbox go to its
  # trash once the others are there.
  #
  # Safe to replay: what already stands in the other mailbox is recognised by its
  # Message-ID and never placed twice. That is also what makes a conversation come
  # back to a mailbox it had left, or join one that had received the same email.
  class Carrying
    # Enough to find the thread; Gmail refuses an endless question.
    CLUES = 10

    def initialize(transfer)
      @transfer = transfer
      @conversation = transfer.mail_conversation
      @source = transfer.from_mailbox.gmail
      @mailbox = transfer.moving? ? transfer.to_mailbox : @conversation.mailbox
      @target = @mailbox.gmail
    end

    def call(thread_id)
      emails = read(@source, thread_id)
      @thread_id = @transfer.moving? ? @transfer.to_thread_id || known_thread(emails) : @conversation.gmail_thread_id
      place(emails)
      arrived = @thread_id ? read(@target, @thread_id) : []
      raise ApiError.new("nothing arrived", code: "not_arrived") if arrived.empty?

      settle(arrived) if @transfer.moving?
      ThreadSync.new(@mailbox, gmail: @target).call(@thread_id, sent: sent_ids(emails))
      emails.each { |email| clear(email) if stands?(@transfer.carried[email.gmail_id], arrived) }
      # The team may have changed its mind on the way.
      MailInboxJob.perform_later(@conversation) if @conversation.reload.misplaced?
      MailFilingJob.perform_later(@mailbox) if @conversation.newsletter
    end

    private

    # What the team sees of a thread, oldest first.
    def read(gmail, thread_id)
      Array(gmail.thread(thread_id)&.fetch("messages", nil)).map { |m| MessageParser.new(m, fetch_body: ->(*) { "" }) }
                                                            .reject { |m| m.draft? || m.chat? || m.hidden? }.sort_by(&:sent_at)
    end

    # The thread these emails already have there. The next email of a thread shared
    # before joins what was shared then.
    def known_thread(emails)
      before = MailTransfer.done.where(from_mailbox: @transfer.from_mailbox, to_mailbox: @mailbox, from_thread_id: @transfer.from_thread_id).order(:id).last
      return before.to_thread_id if before && @mailbox.conversations.visible.exists?(gmail_thread_id: before.to_thread_id)

      ids = emails.last(CLUES).filter_map(&:message_id).map { |id| id.delete("<>") }.grep(/\A[^\s"(){}]+\z/)
      return nil if ids.empty?

      Array(@target.threads(query: ids.map { |id| "rfc822msgid:#{id}" }.join(" OR "), limit: 1)["threads"]).first&.fetch("id")
    end

    def place(emails)
      there = @thread_id ? read(@target, @thread_id).filter_map { |m| [ m.message_id, m.gmail_id ] if m.message_id }.to_h : {}
      emails.each do |email|
        next if @transfer.carried.key?(email.gmail_id)

        if (id = there[email.message_id])
          @transfer.carry!(email.gmail_id, id, thread_id: @thread_id, copy: false)
        else
          answer = @target.insert(@source.raw(email.gmail_id), labels: labels(email), thread_id: @thread_id)
          @thread_id ||= answer.fetch("threadId")
          @transfer.carry!(email.gmail_id, answer.fetch("id"), thread_id: @thread_id, copy: true)
        end
      end
    end

    def labels(email)
      return [] if outgoing?(email)

      inbox = @transfer.moving? ? @conversation.belongs_in_inbox? : email.in_inbox?
      [ ("INBOX" if inbox), ("UNREAD" if email.labels.include?("UNREAD")) ].compact
    end

    # Gmail only says « sent » of what left the mailbox it stands in.
    def outgoing?(email) = email.outgoing? || rows[email.gmail_id]&.outgoing
    def sent_ids(emails) = emails.select { |m| outgoing?(m) }.filter_map { |m| @transfer.carried[m.gmail_id] }
    def rows = @rows ||= @conversation.messages.index_by(&:gmail_id)

    # The conversation takes its place in the other mailbox. Its emails keep their
    # author, and one that stood there already for the same thread joins it.
    def settle(arrived)
      ids = arrived.map(&:gmail_id)
      mine = rows
      MailConversation.transaction do
        @conversation.lock!
        twin = @mailbox.conversations.where.not(id: @conversation.id).lock.find_by(gmail_thread_id: @thread_id)
        @conversation.absorb!(twin) if twin
        places = @transfer.carried.select { |_, id| ids.include?(id) }.to_a.uniq(&:last).to_h
        mine.each { |gmail_id, row| places[gmail_id] ? row.update!(mailbox: @mailbox, gmail_id: places[gmail_id]) : row.destroy! }
        MailInvitation.follow!(@conversation.messages.select(:id), @mailbox)
        @conversation.update!(gmail_thread_id: @thread_id, in_inbox: arrived.any?(&:in_inbox?), filed_in_gmail: false)
        @transfer.update!(status: "done")
      end
    end

    # Nothing leaves the first mailbox before its copy has been seen in the other.
    def stands?(id, arrived) = arrived.any? { |m| m.gmail_id == id } || @target.message(id).present?

    def clear(email)
      @source.trash_message(email.gmail_id)
    rescue ApiError => e
      raise unless e.not_found?
    end
  end
end
