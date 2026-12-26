module Mailboxes
  # The invitations a mailbox received before My Semisto read them, once: their
  # email is here, not what its calendar file says. Those already read are not
  # read again when Google interrupts.
  class InvitationsCatchUp
    RECENT = 60.days

    def initialize(mailbox, gmail: mailbox.gmail)
      @mailbox = mailbox
      @gmail = gmail
    end

    def call
      emails.find_each { |message| read(message) }
      @mailbox.update!(invitations_read_at: Time.current)
    end

    private

    def emails
      calendars = MailAttachment.where(content_type: MessageParser::CALENDARS).select(:mail_message_id)
      @mailbox.messages.where(id: calendars, outgoing: false, sent_at: RECENT.ago..)
              .where.not(id: @mailbox.invitations.where.not(mail_message_id: nil).select(:mail_message_id))
    end

    def read(message)
      parsed = MessageParser.new(@gmail.message(message.gmail_id), fetch_body: ->(id) { @gmail.attachment(message.gmail_id, id) })
      return if parsed.meetings.empty?

      MailInvitation.record!(message, parsed.meetings)
      message.mail_attachments.where(content_type: MessageParser::CALENDARS).update_all(inline: true)
    rescue ApiError => e
      raise unless e.not_found?
    end
  end
end
