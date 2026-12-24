module Mailboxes
  # The newsletters of one mailbox, as Gmail should show them.
  class Filing
    LABEL = "Newsletters".freeze
    # What Gmail changes in one request.
    MESSAGES = 1000
    CONVERSATIONS = 200

    def initialize(mailbox)
      @mailbox = mailbox
      @gmail = mailbox.gmail
    end

    def call
      here = @mailbox.conversations.visible.where.not(gmail_thread_id: nil)
      filed = here.where.not(mail_newsletter_id: nil)
      change(filed.where("filed_in_gmail = FALSE OR in_inbox = TRUE"), add: [ :label ], remove: [ "INBOX" ], in_inbox: false, filed_in_gmail: true)
      back = here.where(mail_newsletter_id: nil, filed_in_gmail: true)
      change(back.where(status: "done"), remove: [ :label ], filed_in_gmail: false)
      change(back.where.not(status: "done"), add: [ "INBOX" ], remove: [ :label ], in_inbox: true, filed_in_gmail: false)
      look_for_ways_out
    end

    private

    def change(conversations, add: [], remove: [], **now)
      conversations.in_batches(of: CONVERSATIONS) do |batch|
        ids = batch.pluck(:id)
        messages = MailMessage.visible.where(mail_conversation_id: ids).pluck(:gmail_id)
        messages.each_slice(MESSAGES) { |slice| modify(slice, add: add, remove: remove) }
        # Filed or taken out meanwhile: the next run sees to it.
        MailConversation.where(id: ids).update_all(now)
      end
    end

    # A label someone deleted in Gmail is made again.
    def modify(messages, add:, remove:)
      retried = false
      begin
        @gmail.modify_messages(messages, add: names(add), remove: names(remove))
      rescue ApiError => e
        raise if retried || e.http_status != 400 || @mailbox.newsletters_label_id.nil?

        retried = true
        @mailbox.update!(newsletters_label_id: nil)
        retry
      end
    end

    def names(labels) = labels.map { |l| l == :label ? label_id : l }

    def label_id
      @mailbox.newsletters_label_id || (@gmail.label_id(LABEL) || @gmail.create_label(LABEL)).tap { |id| @mailbox.update!(newsletters_label_id: id) }
    end

    # The emails imported before 2026-12-24 were kept without it.
    def look_for_ways_out
      MailNewsletter.where(id: @mailbox.conversations.visible.select(:mail_newsletter_id)).find_each do |newsletter|
        latest = newsletter.unsubscription.latest(@mailbox)
        next if latest.nil? || latest.unsubscribe

        latest.update!(unsubscribe: MessageParser.new(@gmail.headers(latest.gmail_id, MessageParser::UNSUBSCRIBE)).unsubscribe)
      rescue ApiError => e
        raise unless e.not_found?
      end
    end
  end
end
