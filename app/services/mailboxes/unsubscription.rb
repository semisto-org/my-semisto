module Mailboxes
  # Leaving a letter, in every mailbox that receives it, the way its emails say:
  # one request to the sender (RFC 8058), or an email from the mailbox. When it
  # only gives a web page, a person has to open it.
  class Unsubscription
    def initialize(newsletter)
      @newsletter = newsletter
    end

    # The last issue received here: its link is the one that still works.
    def latest(mailbox)
      MailMessage.visible.where(mailbox: mailbox, outgoing: false, mail_conversation_id: @newsletter.conversations.select(:id)).order(:sent_at, :id).last
    end

    # [{mailbox, way: "automatic" | "page", url}], without the mailboxes whose
    # emails say nothing.
    def ways
      mailboxes.filter_map do |mailbox|
        how = latest(mailbox)&.unsubscribe.presence or next
        if how["one_click"] || (how["mailto"] && mailbox.active?) then { mailbox: mailbox.name, way: "automatic", url: nil }
        elsif how["url"] then { mailbox: mailbox.name, way: "page", url: how["url"] }
        end
      end
    end

    # Returns the names of the mailboxes that have left.
    def call
      mailboxes.select { |mailbox| leave(mailbox, latest(mailbox)&.unsubscribe || {}) }.map(&:name)
    end

    private

    def mailboxes = @mailboxes ||= @newsletter.mailboxes.to_a

    def leave(mailbox, how)
      return true if how["one_click"] && OneClick.new(how["url"]).call
      return false unless how["mailto"] && mailbox.active?

      message = email(mailbox, how["mailto"])
      message ? mailbox.gmail.send_message(message).present? : false
    rescue ApiError => e
      Rails.error.report(e, handled: true, context: { source: "Mailboxes::Unsubscription", newsletter: @newsletter.id })
      false
    end

    def email(mailbox, mailto)
      address, query = mailto.sub(/\Amailto:/i, "").split("?", 2)
      to = CGI.unescapeURIComponent(address.to_s)
      return nil unless to.match?(URI::MailTo::EMAIL_REGEXP)

      asked = URI.decode_www_form(query.to_s.gsub("+", "%2B")).to_h.transform_keys(&:downcase)
      message = ::Mail.new(charset: "UTF-8", from: mailbox.email_address, to: to)
      message.subject = asked["subject"].to_s.squish.truncate(500).presence || "unsubscribe"
      message.body = asked["body"].to_s.truncate(2000).presence || "unsubscribe"
      message.encoded
    rescue ArgumentError
      nil
    end
  end
end
