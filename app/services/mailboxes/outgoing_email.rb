module Mailboxes
  # A delivery written as an email: who it comes from, the thread it belongs to,
  # the text and its formatted twin, what it answers, the files.
  class OutgoingEmail
    def self.clean_name(name) = name.to_s.delete("\r\n\"<>").squish.presence

    def initialize(delivery, sender_name: nil)
      @delivery = delivery
      @sender_name = sender_name
    end

    def to_s = mail.encoded

    private

    def mail
      email = ::Mail.new(charset: "UTF-8")
      email.from = address(@sender_name || @delivery.mailbox.name, @delivery.mailbox.email_address)
      email.to = people(@delivery.to_people) if @delivery.to_people.any?
      email.cc = people(@delivery.cc_people) if @delivery.cc_people.any?
      hide(email)
      email.subject = @delivery.subject.to_s.squish
      thread(email)
      if @delivery.files.any?
        email.content_type = "multipart/mixed"
        email.add_part(both(::Mail::Part.new(content_type: "multipart/alternative")))
        @delivery.files.each { |file| email.attachments[file.filename.to_s] = { mime_type: file.content_type, content: file.download } }
      else
        both(email)
      end
      email
    end

    # Gmail reads who is hidden in the email it is handed, and takes them out
    # before it leaves.
    def hide(email)
      return if @delivery.bcc_people.empty?

      email.bcc = people(@delivery.bcc_people)
      email[:bcc].include_in_headers = true
    end

    def both(part)
      plain, formatted = text, html
      part.text_part = ::Mail::Part.new { content_type "text/plain; charset=UTF-8"; body plain }
      part.html_part = ::Mail::Part.new { content_type "text/html; charset=UTF-8"; body formatted }
      part
    end

    # What makes every mail program put the answer in the right thread.
    def thread(email)
      return unless answered&.message_id_header

      email.in_reply_to = answered.message_id_header
      email.references = [ *answered.references_header.to_s.split, answered.message_id_header ].uniq.last(30).join(" ")
    end

    def answered = @answered ||= @delivery.mail_conversation&.messages&.visible&.order(:sent_at, :id)&.last

    def people(list) = list.map { |p| address(p["name"], p["email"]) }

    def address(name, email)
      ::Mail::Address.new(email).tap { |a| a.display_name = self.class.clean_name(name) if name.present? }.format
    end

    def text = [ body.to_text, quoted && "#{intro}\n#{quoted.gsub(/^/, "> ")}" ].compact.join("\n\n")

    def html
      quote = quoted && "<br><div class=\"gmail_quote\"><div>#{h(intro)}</div>" \
                        "<blockquote class=\"gmail_quote\" style=\"margin:0 0 0 .8ex;border-left:1px solid #ccc;padding-left:1ex\">#{rich(quoted)}</blockquote></div>"
      "<div dir=\"ltr\">#{body.to_html}</div>#{quote}"
    end

    def body = @body ||= Markup.new(@delivery.body_text)

    # Only the email being answered, without the history it carried itself.
    def quoted = @quoted ||= answered && TextBody.new(answered.body_text).text.presence

    def intro
      "Le #{I18n.l(answered.sent_at.to_date, format: :long, locale: :fr)} à #{answered.sent_at.strftime("%H:%M")}, " \
        "#{answered.from_name.presence || answered.from_email} a écrit :"
    end

    def rich(text)
      h(text).gsub(Markup::LINK) { |url| %(<a href="#{url}">#{url}</a>) }.gsub(/\r?\n/, "<br>\n")
    end

    def h(text) = ERB::Util.html_escape(text).to_str
  end
end
