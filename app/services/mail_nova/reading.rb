module MailNova
  # What Nova reads of a conversation, as text: its emails, what the team said,
  # and the earlier exchanges with the same person.
  class Reading
    MESSAGES = 12
    MESSAGE_MAX = 6_000
    COMMENTS = 20
    PAST = 5
    FOUND = 6
    EXCERPT = 700

    def initialize(conversation)
      @conversation = conversation
      @mailbox = conversation.mailbox
    end

    def to_s
      [ "Boîte : #{@mailbox.name} (#{@mailbox.email_address})", "Objet : #{quoted(@conversation.subject)}", emails, comments, past ].compact.join("\n\n")
    end

    # What a search brings back, for the team only.
    def self.found(conversations)
      rows = conversations.map { |c| summary(c) }
      rows.empty? ? "Rien trouvé." : rows.join("\n")
    end

    def self.summary(conversation)
      lines = conversation.messages.visible.order(:sent_at, :id).last(3).map { |m| "#{line(m)} : #{written(m).squish.truncate(EXCERPT)}" }
      "<conversation objet=\"#{plain(conversation.subject)}\" boîte=\"#{plain(conversation.mailbox.name)}\">\n#{lines.join("\n")}\n</conversation>"
    end

    def self.written(message) = plain(Mailboxes::TextBody.new(message.body_text).text)
    def self.line(message) = "#{I18n.l(message.sent_at.to_date, format: :long)}, #{message.outgoing ? 'nous' : plain(message.from_name.presence || message.from_email)}"
    # Nobody closes our tags from inside an email.
    def self.plain(text) = text.to_s.tr("<>", "‹›")

    private

    def quoted(text) = "« #{self.class.plain(text)} »"

    def emails
      all = @conversation.messages.visible.includes(:mail_attachments, :author).order(:sent_at, :id).to_a
      left_out = all.size - MESSAGES
      [ ("(#{left_out} emails plus anciens ne sont pas montrés)" if left_out.positive?), *all.last(MESSAGES).map { |m| email(m) } ].compact.join("\n")
    end

    def email(message)
      files = message.mail_attachments.reject(&:inline).map { |f| self.class.plain(f.filename) }
      author = message.outgoing ? "nous#{" (#{message.author.display_name})" if message.author}" : self.class.plain("#{message.from_name} #{message.from_email}".strip)
      <<~TXT.strip
        <email date="#{I18n.l(message.sent_at, format: :long)}" de="#{author.tr('"', "'")}">
        #{self.class.written(message).truncate(MESSAGE_MAX)}#{"\nPièces jointes, que tu ne peux pas ouvrir : #{files.join(', ')}" if files.any?}
        </email>
      TXT
    end

    def comments
      rows = @conversation.comments.where(thinking_since: nil).includes(:creator).order(:created_at, :id).last(COMMENTS)
      return if rows.empty?

      "Ce que l'équipe s'est dit, que la personne ne voit pas :\n" +
        rows.map { |c| "<comment de=\"#{self.class.plain(c.creator&.display_name || 'ancien membre').tr('"', "'")}\">#{self.class.plain(c.body)}</comment>" }.join("\n")
    end

    # With this person only: a draft goes out to them.
    def past
      email = @conversation.correspondent_email or return
      rows = MailConversation.visible.at_work.where(mailbox_id: @mailbox.hub.mailboxes.confirmed.select(:id), correspondent_email: email)
                             .where.not(id: @conversation.id).order(last_message_at: :desc).limit(PAST).to_a
      "Échanges précédents avec cette personne :\n#{self.class.found(rows)}" if rows.any?
    end
  end
end
