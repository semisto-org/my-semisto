module Mailboxes
  # Brings ONE conversation in line with Gmail: its messages, its attachments,
  # and the status the team sees. Safe to replay; the import, the minute sync and
  # a reply sent from the app all go through here.
  #
  # What Gmail tells us about the status (Michael, 2026-12-23: people keep using
  # Gmail without getting in anyone's way):
  #   • an email arrives in the inbox      → « À traiter », even if it was done
  #   • someone replies from Gmail         → « Traité »
  #   • archived in Gmail                  → « Traité »
  #   • put back in the inbox in Gmail     → « À traiter »
  #   • moved to trash or spam             → out of the lists
  # Only a CHANGE counts: a conversation done here whose email is still in the
  # inbox stays done.
  class ThreadSync
    # At first sight, only what is recent and still in the inbox waits for someone.
    FRESH = 30.days

    def initialize(mailbox, gmail: mailbox.gmail)
      @mailbox = mailbox
      @gmail = gmail
    end

    def call(thread_id)
      payload = @gmail.thread(thread_id)
      messages = Array(payload && payload["messages"]).map { |m| MessageParser.new(m, fetch_body: ->(id) { @gmail.attachment(m["id"], id) }) }
      store(thread_id, messages.reject { |m| m.draft? || m.chat? })
    end

    private

    def store(thread_id, parsed)
      attempts ||= 0
      arrived = false
      conversation = MailConversation.transaction do
        conversation = @mailbox.conversations.lock.find_by(gmail_thread_id: thread_id)
        return nil if conversation.nil? && parsed.none? { |m| !m.hidden? }

        conversation ||= @mailbox.conversations.create!(gmail_thread_id: thread_id)
        arrived = update(conversation, parsed)
        conversation
      end
      MailNotice.tell(conversation, kind: "mail_message", to: conversation.assignee) if arrived
      conversation
    rescue ActiveRecord::RecordNotUnique
      # The import and the sync met on the same new thread: the other one won.
      raise if (attempts += 1) > 1

      retry
    end

    # True when a new email waits for the person it is given to.
    def update(conversation, parsed)
      first_sight = conversation.previously_new_record?
      known = conversation.messages.index_by(&:gmail_id)
      fresh = parsed.reject { |m| known.key?(m.gmail_id) }

      fresh.each { |m| create_message(conversation, m) }
      parsed.each { |m| known[m.gmail_id]&.then { |row| row.update!(hidden: m.hidden?) if row.hidden != m.hidden? } }
      (known.keys - parsed.map(&:gmail_id)).each { |id| known[id].update!(hidden: true) unless known[id].hidden }

      visible = parsed.reject(&:hidden?).sort_by(&:sent_at)
      if visible.empty?
        conversation.update!(hidden: true, in_inbox: false)
        return false
      end

      in_inbox = visible.any?(&:in_inbox?)
      news = fresh.reject(&:hidden?).sort_by(&:sent_at)
      status = first_sight ? first_status(visible, in_inbox) : next_status(conversation, news, in_inbox)
      conversation.assign_attributes(summary(conversation, visible).merge(hidden: false, in_inbox: in_inbox))
      if status && status != conversation.status
        conversation.assign_attributes(status: status, waiting_until: nil)
      end
      conversation.save!
      !first_sight && in_inbox && news.any? && !news.last.outgoing? && conversation.assignee.present?
    end

    def first_status(visible, in_inbox)
      last = visible.last
      in_inbox && !last.outgoing? && last.sent_at > FRESH.ago ? "to_handle" : "done"
    end

    # nil: nothing Gmail did changes the status.
    def next_status(conversation, fresh, in_inbox)
      last = fresh.last
      if last && !last.outgoing? then in_inbox ? "to_handle" : nil
      elsif last then "done"
      elsif conversation.in_inbox && !in_inbox then "done"
      elsif !conversation.in_inbox && in_inbox then "to_handle"
      end
    end

    def summary(conversation, visible)
      last = visible.last
      inbound = visible.reject(&:outgoing?)
      person = correspondent(inbound.last, visible)
      {
        subject: visible.first.subject&.truncate(500), snippet: last.snippet.presence || last.text.squish.truncate(200),
        correspondent_name: person&.name&.truncate(255), correspondent_email: person&.email&.truncate(255),
        messages_count: visible.size, has_attachments: visible.any? { |m| m.attachments.any? { |a| !a.inline } },
        last_message_at: last.sent_at, last_inbound_at: inbound.last&.sent_at, last_outbound_at: visible.select(&:outgoing?).last&.sent_at
      }
    end

    # Who wrote to us last, or who we wrote to. A form of our own website writes
    # from our address: the person is then in « Reply-To ».
    def correspondent(inbound, visible)
      return visible.first.to.first if inbound.nil?

      ours = inbound.from.email.nil? || inbound.from.email == @mailbox.email_address
      ours && inbound.reply_to ? inbound.reply_to : inbound.from
    end

    def create_message(conversation, parsed)
      text = parsed.text
      message = conversation.messages.create!(
        mailbox: @mailbox, gmail_id: parsed.gmail_id, message_id_header: parsed.message_id&.truncate(998), references_header: parsed.references,
        list_id: parsed.list_id, from_name: parsed.from.name&.truncate(255), from_email: parsed.from.email&.truncate(255),
        reply_to_email: parsed.reply_to&.email&.truncate(255), to_people: parsed.to.map(&:to_h), cc_people: parsed.cc.map(&:to_h),
        subject: parsed.subject&.truncate(998), body_text: text, body_html: parsed.html, outgoing: parsed.outgoing?, hidden: parsed.hidden?,
        sent_at: parsed.sent_at,
        search_vector: MailMessage.search_words(parsed.subject, [ parsed.from, *parsed.to, *parsed.cc ].flat_map { |p| [ p.name, p.email ] },
                                                parsed.attachments.map(&:filename), text).join(" ")
      )
      parsed.attachments.each { |a| message.mail_attachments.create!(a.to_h) }
      message
    end
  end
end
