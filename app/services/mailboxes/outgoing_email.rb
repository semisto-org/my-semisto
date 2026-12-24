module Mailboxes
  # A delivery written as an email: who it comes from, the thread it belongs to,
  # the text and its formatted twin, what it answers, the files.
  class OutgoingEmail
    # What every mail program can show in a text.
    PICTURES = %w[image/png image/jpeg image/gif image/webp].freeze
    Inline = Data.define(:filename, :content_type, :content_id, :bytes)
    private_constant :Inline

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
      if attached.any?
        email.content_type = "multipart/mixed"
        email.add_part(both(::Mail::Part.new(content_type: "multipart/alternative")))
        attached.each { |file| email.attachments[file.filename.to_s] = { mime_type: file.content_type, content: file.download } }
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
      page = ::Mail::Part.new { content_type "text/html; charset=UTF-8"; body formatted }
      return part.tap { part.html_part = page } if pictures.empty?

      part.content_type = "multipart/alternative"
      part.add_part(with_pictures(page))
      part
    end

    # The page and the pictures it shows, by their Content-ID.
    def with_pictures(page)
      ::Mail::Part.new(content_type: "multipart/related").tap do |related|
        related.add_part(page)
        pictures.each do |picture|
          related.attachments.inline[picture.filename] = { mime_type: picture.content_type, content: picture.bytes }
          related.attachments.last.content_id = "<#{picture.content_id}>"
        end
      end
    end

    def pictures = @pictures ||= placed.map { |file, id| Inline.new(file.filename.to_s, file.content_type, id, file.download) } + carried_pictures

    # The files the text shows, each with its Content-ID.
    def placed
      @placed ||= @delivery.files.select { |f| PICTURES.include?(f.content_type) }.index_by { |f| f.filename.to_s }.slice(*body.pictures).values
                           .to_h { |f| [ f, "#{Digest::SHA256.hexdigest(f.blob.key).first(24)}@picture" ] }
    end

    def attached = @delivery.files.reject { |f| placed.key?(f) }

    # Those the forwarded email shows, and that Gmail still has.
    def carried_pictures
      return [] if forwarded.nil?

      forwarded.pictures.values.select { |p| forwarded.body_html.to_s.include?("cid:#{p.content_id}") }
               .filter_map { |p| AttachmentFile.new(p).read&.then { |bytes| Inline.new(p.filename, p.content_type, p.content_id, bytes) } }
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

    def text = [ body.to_text, quoted && "#{intro}\n#{quoted.gsub(/^/, "> ")}", forwarded && "#{carried.join("\n")}\n\n#{forwarded.body_text}" ].compact.join("\n\n")

    def html
      quote = quoted && "<br><div class=\"gmail_quote\"><div>#{h(intro)}</div>" \
                        "<blockquote class=\"gmail_quote\" style=\"margin:0 0 0 .8ex;border-left:1px solid #ccc;padding-left:1ex\">#{rich(quoted)}</blockquote></div>"
      "<div dir=\"ltr\">#{body.to_html(placed.to_h { |file, id| [ file.filename.to_s, "cid:#{id}" ] })}</div>#{quote}#{forwarded && carried_page}"
    end

    # A draft never carries another email.
    def forwarded = @delivery.try(:forwards)

    # What says whose email it is, in the words mail programs know.
    def carried
      m = forwarded
      written = ->(people) { people.map { |p| p["name"].present? ? "#{p["name"]} <#{p["email"]}>" : p["email"] }.join(", ") }
      [
        "---------- Message transféré ----------",
        "De : #{written.([ { "name" => m.from_name, "email" => m.from_email } ])}",
        "Date : #{I18n.l(m.sent_at.to_date, format: :long, locale: :fr)} à #{m.sent_at.strftime("%H:%M")}",
        "Objet : #{m.subject}",
        ("À : #{written.(m.to_people)}" if m.to_people.any?),
        ("Cc : #{written.(m.cc_people)}" if m.cc_people.any?)
      ].compact
    end

    def carried_page
      known = pictures.map(&:content_id)
      page = HtmlBody.new(forwarded.body_html, attachment_url: ->(id) { "cid:#{id}" if known.include?(id) }).to_forward if forwarded.body_html.present?
      "<br><div class=\"gmail_quote\"><div dir=\"ltr\">#{carried.map { |line| h(line) }.join("<br>")}</div><br>#{page || rich(forwarded.body_text)}</div>"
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
