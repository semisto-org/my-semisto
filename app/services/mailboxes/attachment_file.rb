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
      body = part(gmail.message(@message.gmail_id)["payload"])&.fetch("body", nil)
      return nil if body.nil?
      return MessageParser.decode(body["data"]) if body["data"].present?

      body["attachmentId"].present? ? gmail.attachment(@message.gmail_id, body["attachmentId"]) : nil
    rescue ApiError => e
      raise unless e.not_found?

      nil
    end

    private

    def part(node)
      return nil if node.nil?
      return node if node["partId"].to_s == @attachment.part_id

      Array(node["parts"]).each { |child| part(child)&.then { |found| return found } }
      nil
    end
  end
end
