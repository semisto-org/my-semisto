module Mailboxes
  # The recent drafts of a mailbox's Gmail, as the Mail space shows them. Asked
  # when Gmail's log speaks of a draft (`HistorySync`). What someone changed here
  # and that has not reached Gmail yet is left alone.
  class DraftsSync
    # Older ones are forgotten ones: they stay in Gmail.
    RECENT = 30.days

    def initialize(mailbox, gmail: mailbox.gmail)
      @mailbox = mailbox
      @gmail = gmail
    end

    def call
      listed = list
      known = rows.index_by(&:gmail_draft_id)
      listed.each do |id, message_id|
        row = known[id]
        next if row && ((row.gmail_message_id == message_id && !row.recipients_missing?) || row.discarded_at || row.ahead? || leaving?(row))

        read(id, row)
      end
      known.except(*listed.keys).each_value { |row| forget(row) unless row.discarded_at || leaving?(row) }
      @mailbox.update!(drafts_synced_at: Time.current)
    end

    private

    def rows = MailDraft.where(gmail_mailbox: @mailbox)
    def leaving?(row) = row.deliveries.pending.exists?

    # { draft id => the email it holds now }
    def list
      found = {}
      page = nil
      loop do
        answer = @gmail.drafts(page_token: page, query: "newer_than:#{RECENT.in_days.to_i}d")
        Array(answer["drafts"]).each { |d| found[d["id"]] = d.dig("message", "id") }
        page = answer["nextPageToken"].presence
        break if page.nil?
      end
      found
    end

    # Sent or thrown away from Gmail; or only too old to be listed.
    def forget(row)
      row.destroy! unless row.version > 1 && @gmail.draft(row.gmail_draft_id, format: "minimal")
    end

    def read(id, row)
      payload = @gmail.draft(id)&.fetch("message", nil) or return
      email = MessageParser.new(payload, fetch_body: ->(part) { @gmail.attachment(payload["id"], part) })
      row ||= rows.new(gmail_draft_id: id, source: "gmail", version: 0)
      place(row, email)
      names = named(email.attachments)
      text = written(email, names)
      shown = Markup.new(text).pictures
      files = names.select { |f, name| !f.inline || shown.include?(name) }.keys
      row.gmail_only = files.sum(&:byte_size) > MailDelivery::FILES_MAX ? "too_large" : nil
      row.assign_attributes(to_people: people(email.to), cc_people: people(email.cc), bcc_people: people(email.bcc),
                            body_text: text, version: row.version + 1, gmail_version: row.version + 1, gmail_message_id: payload["id"])
      row.files = row.gmail_only ? [] : files.filter_map { |f| attached(payload, f, names[f]) }
      row.save!
    rescue ActiveRecord::RecordNotUnique
      # Another run has just brought it.
      nil
    rescue ApiError
      raise
    rescue StandardError => e
      # One unreadable draft never hides the others.
      Rails.error.report(e, handled: true, context: { source: "mailboxes.drafts", mailbox: @mailbox.id })
    end

    # Bold, lists and pictures come with it; the history underneath does not.
    def written(email, names)
      pictures = names.filter_map { |f, name| [ f.content_id, name ] if f.inline && OutgoingEmail::PICTURES.include?(f.content_type) }.to_h
      TextBody.new(email.html && MarkupFromHtml.new(email.html, pictures: pictures).to_s.presence || email.text).text
    end

    # Pasted pictures are all called « image.png »: the text needs to tell them apart.
    def named(files)
      taken = Set.new
      files.index_with do |file|
        whole = ActiveStorage::Filename.new(file.filename).to_s
        name, number = whole, 1
        name = "#{File.basename(whole, ".*")}-#{number += 1}#{File.extname(whole)}" until taken.add?(name)
        name
      end
    end

    def attached(payload, file, name)
      bytes = MessageParser.file(payload["payload"], file.part_id) { |part| @gmail.attachment(payload["id"], part) }
      { io: StringIO.new(bytes), filename: name, content_type: file.content_type } if bytes
    end

    # An answer goes with its conversation, brought here first when we do not have it.
    def place(row, email)
      return if row.mail_conversation

      conversation = @mailbox.conversations.visible.find_by(gmail_thread_id: email.thread_id)
      conversation ||= ThreadSync.new(@mailbox, gmail: @gmail).call(email.thread_id) if email.references
      # An issue of a newsletter is not answered here.
      conversation = nil if conversation && (conversation.hidden || conversation.newsletter)
      row.mail_conversation = conversation
      row.mailbox = conversation ? nil : @mailbox
      row.subject = conversation ? nil : email.subject&.truncate(500)
    end

    def people(list) = list.filter_map { |p| { "name" => p.name&.truncate(200), "email" => p.email } if p.email.to_s.match?(URI::MailTo::EMAIL_REGEXP) }
  end
end
