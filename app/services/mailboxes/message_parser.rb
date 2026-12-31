module Mailboxes
  # A Gmail message (`format=full`) turned into plain values.
  class MessageParser
    Person = Data.define(:name, :email)
    Attachment = Data.define(:part_id, :filename, :content_type, :byte_size, :content_id, :inline)

    # Beyond this, the formatted body is dropped and the text stays.
    HTML_MAX = 2.megabytes
    TEXT_MAX = 500.kilobytes
    CALENDARS = %w[text/calendar application/ics].freeze

    # Gmail encodes in base64url, with or without padding.
    def self.decode(data)
      Base64.urlsafe_decode64(data.to_s)
    rescue ArgumentError
      "".b
    end

    # `fetch_body` reads a body too long to travel with the message (attachment id → bytes).
    def initialize(payload, fetch_body: nil)
      @payload = payload
      @fetch_body = fetch_body
      @texts = []
      @htmls = []
      @attachments = []
      @calendars = []
      walk(payload["payload"] || {})
    end

    def gmail_id = @payload["id"]
    def thread_id = @payload["threadId"]
    def labels = Array(@payload["labelIds"])
    def draft? = labels.include?("DRAFT")
    def chat? = labels.include?("CHAT")
    def spam? = labels.include?("SPAM")
    def hidden? = spam? || labels.include?("TRASH")
    def in_inbox? = labels.include?("INBOX") && !hidden?

    # Written to me by someone, still unread: neither a letter, nor what a machine
    # sends, nor what Gmail files under its other tabs.
    TABS = %w[CATEGORY_PROMOTIONS CATEGORY_SOCIAL CATEGORY_UPDATES CATEGORY_FORUMS].freeze
    def calls_me? = in_inbox? && !outgoing? && labels.include?("UNREAD") && !labels.intersect?(TABS) && !automatic?
    def automatic? = list_id.present? || unsubscribe.present? || [ nil, "no" ].exclude?(header("Auto-Submitted")&.downcase) || header("Precedence").to_s.match?(/bulk|list|junk/i)

    # Sent by us. A website form that writes from our own address TO our own
    # address sits in the inbox: that one is received, not sent.
    def outgoing? = @outgoing || (labels.include?("SENT") && !labels.include?("INBOX"))
    # Known otherwise: an email we sent keeps this when it changes mailbox.
    attr_writer :outgoing

    def snippet = clean(CGI.unescapeHTML(@payload["snippet"].to_s)).squish
    def subject = header("Subject")
    def message_id = header("Message-ID")
    def references = [ header("References"), header("In-Reply-To") ].compact_blank.join(" ").split.uniq.join(" ").presence
    def list_id = header("List-ID")&.then { |v| v[/<([^>]+)>/, 1] || v }&.downcase&.truncate(255, omission: "")

    UNSUBSCRIBE = %w[List-Unsubscribe List-Unsubscribe-Post].freeze

    # How to leave the list, as the email says it (RFC 2369 and 8058).
    def unsubscribe
      ways = part_header(@payload["payload"] || {}, UNSUBSCRIBE.first).to_s.scan(/<\s*([^>]+?)\s*>/).flatten.map { |w| clean(w).delete(" \t\r\n") }
      url = ways.find { |w| w.match?(%r{\Ahttps://}i) && w.length <= 2000 }
      one_click = url && part_header(@payload["payload"], UNSUBSCRIBE.last).to_s.match?(/List-Unsubscribe=One-Click/i)
      { "url" => url, "one_click" => (true if one_click), "mailto" => ways.find { |w| w.match?(/\Amailto:/i) && w.length <= 1000 } }.compact
    end

    def sent_at
      ms = @payload["internalDate"].to_i
      ms.positive? ? Time.zone.at(ms / 1000.0) : Time.current
    end

    def from = people("From").first || Person.new(name: nil, email: nil)
    def reply_to = people("Reply-To").first
    def to = people("To")
    def cc = people("Cc")
    def bcc = people("Bcc")

    def html
      body = @htmls.join("\n")
      body.presence if body.bytesize <= HTML_MAX
    end

    def text
      body = @texts.join("\n\n").presence || html_to_text(@htmls.join("\n"))
      body.truncate_bytes(TEXT_MAX, omission: "…").strip
    end

    # The calendar file of an invitation is what the screen shows as one, not a
    # file someone sent.
    def attachments = invitees? ? @attachments.map { |a| CALENDARS.include?(a.content_type) ? a.with(inline: true) : a } : @attachments

    # Told by how the email is made, without reading the file.
    def invitees? = @calendars.any? { |part| invitation_kind(part) }

    # What it invites to. Read once, when the email arrives.
    def meetings
      return [] if outgoing?

      @meetings ||= @calendars.select { |part| invitation_kind(part) }.min_by { |part| part.dig("body", "data").present? ? 0 : 1 }
                              .then { |part| part ? CalendarFile.new(read_text(part), kind: invitation_kind(part)).meetings : [] }
    end

    # The bytes of a file, found by its place in the email; `fetch` reads those
    # that did not travel with it.
    def self.file(payload, part_id, &fetch)
      return nil if payload.nil?
      return Array(payload["parts"]).each { |part| file(part, part_id, &fetch)&.then { |found| return found } } && nil unless payload["partId"].to_s == part_id

      body = payload["body"] || {}
      return decode(body["data"]) if body["data"].present?

      body["attachmentId"].present? ? fetch.call(body["attachmentId"]) : nil
    end

    private

    def walk(part)
      type = part["mimeType"].to_s.downcase
      children = Array(part["parts"])
      filename = clean(part["filename"].to_s)
      body = part["body"] || {}
      attached = part_header(part, "Content-Disposition").to_s.downcase.start_with?("attachment")
      @calendars << part if CALENDARS.include?(type)

      if filename.blank? && !attached && %w[text/plain text/html].include?(type)
        (type == "text/html" ? @htmls : @texts) << read_text(part)
      elsif children.any? && type != "message/rfc822"
        children.each { |child| walk(child) }
      elsif body["attachmentId"].present? || filename.present?
        add_attachment(part, type, filename, attached)
      end
    end

    # « method=REQUEST », beside the type of the part: what a program that invites says.
    def invitation_kind(part)
      kind = part_header(part, "Content-Type").to_s[/method="?(\w+)/i, 1].to_s.upcase
      kind if CalendarFile::GUESTS.include?(kind)
    end

    def add_attachment(part, type, filename, attached)
      content_id = part_header(part, "Content-ID").to_s.delete("<>").strip.presence
      @attachments << Attachment.new(
        part_id: part["partId"].to_s, content_type: type.presence, byte_size: part.dig("body", "size").to_i, content_id: content_id,
        filename: (filename.presence || default_filename(type)).truncate(255),
        # An image the body shows itself (a logo in a signature) is not a file someone sent.
        inline: content_id.present? && !attached && type.start_with?("image/")
      )
    end

    def default_filename(type) = type == "message/rfc822" ? "email.eml" : "fichier"

    def read_text(part)
      body = part["body"] || {}
      bytes = if body["data"].present?
        self.class.decode(body["data"])
      elsif body["attachmentId"].present? && @fetch_body && body["size"].to_i <= HTML_MAX
        @fetch_body.call(body["attachmentId"])
      else
        ""
      end
      to_utf8(bytes, part_header(part, "Content-Type").to_s[/charset="?([^\s;"]+)/i, 1])
    end

    # Gmail usually hands over UTF-8 whatever the header says; when it does not, the header is right.
    def to_utf8(bytes, charset)
      text = bytes.dup.force_encoding(Encoding::UTF_8)
      return clean(text) if text.valid_encoding?

      encoding = Encoding.find(charset.to_s) rescue Encoding::Windows_1252
      clean(bytes.dup.force_encoding(encoding).encode(Encoding::UTF_8, invalid: :replace, undef: :replace))
    end

    # PostgreSQL refuses a NUL character.
    def clean(text) = text.to_s.scrub("").delete("\u0000")

    def header(name) = decode_words(part_header(@payload["payload"] || {}, name)).presence

    def part_header(part, name)
      Array(part["headers"]).find { |h| h["name"].to_s.casecmp?(name) }&.fetch("value", nil)
    end

    def decode_words(value)
      return nil if value.nil?

      clean(::Mail::Encodings.value_decode(value)).squish
    rescue StandardError
      clean(value).squish
    end

    # The names are decoded AFTER the list is cut: an encoded name may hold a comma.
    def people(name)
      raw = part_header(@payload["payload"] || {}, name)
      return [] if raw.blank?

      ::Mail::AddressList.new(::Mail::Encodings.encode_non_usascii(raw, "UTF-8")).addresses.filter_map do |address|
        next if address.address.blank?

        Person.new(name: decode_words(address.display_name).presence, email: clean(address.address).downcase)
      end
    rescue ::Mail::Field::ParseError, EncodingError, ArgumentError
      raw.scan(/[^\s<>,;"]+@[^\s<>,;"]+/).map { |email| Person.new(name: nil, email: clean(email).downcase) }
    end

    def html_to_text(html)
      return "" if html.blank?

      doc = Nokogiri::HTML5.fragment(html)
      doc.css("style, script, head, title").remove
      doc.css("br").each { |node| node.replace("\n") }
      doc.css("p, div, tr, li, h1, h2, h3, h4, blockquote").each { |node| node.add_child("\n") }
      doc.text.gsub(/[ \t\u00a0]+/, " ").gsub(/ *\n */, "\n").gsub(/\n{3,}/, "\n\n").strip
    rescue ArgumentError # nested beyond reason
      ActionController::Base.helpers.strip_tags(html)
    end
  end
end
