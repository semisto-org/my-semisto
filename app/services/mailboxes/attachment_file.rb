module Mailboxes
  # The bytes of an email's file. Gmail names a file differently each time it is
  # asked, so the email is read again to find it by its place.
  class AttachmentFile
    def initialize(attachment)
      @attachment = attachment
      @message = attachment.mail_message
    end

    # nil when Gmail no longer has it.
    def read
      gmail = @message.mailbox.gmail
      MessageParser.file(gmail.message(@message.gmail_id)["payload"], @attachment.part_id) { |id| gmail.attachment(@message.gmail_id, id) }
    rescue ApiError => e
      raise unless e.not_found?

      nil
    end
  end
end
