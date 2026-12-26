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
  #   • moved to trash or spam             → in the trash of the Mail space
  #   • an email Gmail takes for spam      → there too, among the spam
  # Only a CHANGE counts: a conversation done here whose email is still in the
  # inbox stays done. An issue of a newsletter is filed as soon as it arrives.
  class ThreadSync
    # At first sight, only what is recent and still in the inbox waits for someone.
    FRESH = 30.days
    # After a longer silence of the sync, an email is no longer news.
    NEWS = 1.hour

    def initialize(mailbox, gmail: mailbox.gmail)
      @mailbox = mailbox
      @gmail = gmail
    end

    # `sent`: emails placed here that another of our mailboxes had sent.
    def call(thread_id, sent: [])
      payload = @gmail.thread(thread_id)
      messages = Array(payload && payload["messages"]).map { |m| MessageParser.new(m, fetch_body: ->(id) { @gmail.attachment(m["id"], id) }) }
      messages = messages.reject { |m| m.draft? || m.chat? }
      messages.each { |m| m.outgoing = true if sent.include?(m.gmail_id) }
      return nil if elsewhere?(thread_id, messages)

      store(thread_id, messages)
    end

    private

    # A thread of a conversation that changed mailbox: on its way here, or left
    # from here, and what still arrives goes and joins it.
    def elsewhere?(thread_id, messages)
      return false if @mailbox.conversations.exists?(gmail_thread_id: thread_id)
      return true if MailTransfer.moving.exists?(to_mailbox: @mailbox, to_thread_id: thread_id)

      transfer = MailTransfer.followed_from(@mailbox, thread_id, messages.flat_map { |m| m.references.to_s.split }.uniq)
      return false if transfer.nil?

      left = messages.reject { |m| m.hidden? || transfer.carried.key?(m.gmail_id) }
      MailTransferJob.perform_later(transfer, thread_id) if left.any?
      true
    end

    def store(thread_id, parsed)
      attempts ||= 0
      arrived = written = false
      conversation = MailConversation.transaction do
        conversation = @mailbox.conversations.lock.find_by(gmail_thread_id: thread_id)
        return nil if conversation.nil? && parsed.all? { |m| m.hidden? && !m.spam? }

        conversation ||= @mailbox.conversations.create!(gmail_thread_id: thread_id)
        arrived = update(conversation, parsed)
        written = @written
        conversation
      end
      MailDelivery.hold_scheduled!(conversation) if written
      MailNotice.tell(conversation, kind: "mail_message", to: conversation.assignee) if arrived
      MailNotice.tell(conversation, kind: "mail_received", to: @mailbox.owner) if @calls_me
      # Archived or thrown away, here or in Gmail: it no longer calls.
      MailNotice.withdraw!(conversation, @mailbox.owner, kinds: %w[mail_received]) if @mailbox.personal? && !conversation.destroyed? && !conversation.in_inbox
      return nil if conversation.destroyed?

      settle_newsletter(conversation)
      conversation
    rescue ActiveRecord::RecordNotUnique
      # The import and the sync met on the same new thread: the other one won.
      raise if (attempts += 1) > 1

      retry
    end

    # True when a new email waits for the person it is given to.
    def update(conversation, parsed)
      @written = @calls_me = false
      first_sight = conversation.previously_new_record?
      known = conversation.messages.index_by(&:gmail_id)
      fresh = parsed.reject { |m| known.key?(m.gmail_id) }
      parsed.each { |m| m.outgoing = true if known[m.gmail_id]&.outgoing }

      fresh.each { |m| create_message(conversation, m) }
      news = fresh.reject(&:hidden?).sort_by(&:sent_at)
      # Thrown away or brought back here, and Gmail has yet to follow: what the
      # team decided stands, unless someone has just written.
      return false if !conversation.bin_settled? && news.none? && parsed.any?

      parsed.each { |m| known[m.gmail_id]&.then { |row| row.update!(hidden: m.hidden?) if row.hidden != m.hidden? } }
      (known.keys - parsed.map(&:gmail_id)).each { |id| known[id].update!(hidden: true) unless known[id].hidden }

      visible = parsed.reject(&:hidden?).sort_by(&:sent_at)
      if visible.empty?
        @pair = conversation.newsletter unless conversation.hidden
        throw_away(conversation, parsed, first_sight)
        return false
      end

      in_inbox = visible.any?(&:in_inbox?)
      @written = news.any?
      @calls_me = @mailbox.personal? && @mailbox.import_finished? && news.any? { |m| m.calls_me? && m.sent_at > NEWS.ago }
      newsletter = newsletter_of(conversation, visible, news)
      @pair = newsletter if newsletter && (news.any? || conversation.hidden)
      status = if first_sight then first_status(visible, in_inbox)
      elsif newsletter.nil? then next_status(conversation, news, in_inbox)
      end
      conversation.assign_attributes(summary(conversation, visible).merge(hidden: false, in_inbox: in_inbox, newsletter: newsletter))
      # Being brought back: Gmail still has its older emails to return.
      conversation.assign_attributes(gmail_bin: (conversation.gmail_bin unless conversation.binned?), bin: nil, binned_at: nil, binned_by: nil)
      conversation.issue_of = nil if newsletter.nil?
      if status && status != conversation.status
        conversation.assign_attributes(status: status, waiting_until: nil)
      end
      conversation.save!
      !first_sight && in_inbox && newsletter.nil? && news.any? && !news.last.outgoing? && conversation.assignee.present?
    end

    # In Gmail's trash or spam. Erased there once its time was up, it is erased here too.
    def throw_away(conversation, parsed, first_sight)
      return conversation.destroy! if parsed.empty? && conversation.binned?

      parsed = parsed.sort_by(&:sent_at)
      conversation.assign_attributes(summary(conversation, parsed)) if first_sight
      bin = parsed.last.spam? ? "spam" : "trash" if parsed.any?
      conversation.assign_attributes(binned_at: bin && Time.current, binned_by: nil) if bin != conversation.bin
      conversation.update!(hidden: true, in_inbox: false, bin: bin, gmail_bin: bin)
    end

    # The letter this conversation is an issue of. It comes back among the others
    # as soon as someone writes something else in it.
    def newsletter_of(conversation, visible, news)
      return nil if @mailbox.personal?

      received = ->(emails) { emails.reject(&:outgoing?) }
      takes = ->(newsletter, emails) { emails.all? { |m| newsletter.takes?(list_id: m.list_id, sender: m.from.email) } }
      return conversation.newsletter.then { |n| n if takes.(n, received.(news)) } if conversation.newsletter

      letters = received.(visible)
      return nil if letters.empty? || letters.size < visible.size

      MailNewsletter.recognise(@mailbox.hub_id, list_id: letters.last.list_id, sender: letters.last.from.email)&.then { |n| n if takes.(n, letters) }
    end

    # Gmail follows, and an issue already received elsewhere is shown once.
    def settle_newsletter(conversation)
      @pair&.pair!(subject: conversation.subject)
      @pair = nil
      filed = conversation.mail_newsletter_id.present?
      MailFilingJob.perform_later(@mailbox) if !conversation.hidden && (filed ? !conversation.filed_in_gmail || conversation.in_inbox : conversation.filed_in_gmail)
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
      return visible.first.then { |m| [ *m.to, *m.cc, *m.bcc ].first } if inbound.nil?

      ours = inbound.from.email.nil? || inbound.from.email.in?(@mailbox.sister_addresses)
      ours && inbound.reply_to ? inbound.reply_to : inbound.from
    end

    def create_message(conversation, parsed)
      text = parsed.text
      message = conversation.messages.create!(
        mailbox: @mailbox, gmail_id: parsed.gmail_id, message_id_header: parsed.message_id&.truncate(998), references_header: parsed.references,
        list_id: parsed.list_id, unsubscribe: parsed.unsubscribe, from_name: parsed.from.name&.truncate(255), from_email: parsed.from.email&.truncate(255),
        reply_to_email: parsed.reply_to&.email&.truncate(255), to_people: parsed.to.map(&:to_h), cc_people: parsed.cc.map(&:to_h),
        bcc_people: parsed.bcc.map(&:to_h),
        subject: parsed.subject&.truncate(998), body_text: text, body_html: parsed.html, outgoing: parsed.outgoing?, hidden: parsed.hidden?,
        sent_at: parsed.sent_at,
        search_vector: MailMessage.search_words(parsed.subject, [ parsed.from, *parsed.to, *parsed.cc, *parsed.bcc ].flat_map { |p| [ p.name, p.email ] },
                                                parsed.attachments.map(&:filename), text).join(" ")
      )
      parsed.attachments.each { |a| message.mail_attachments.create!(a.to_h) }
      MailInvitation.record!(message, parsed.meetings)
      message
    end
  end
end
