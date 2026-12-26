module Mailboxes
  # One mailbox's Gmail, through its own token.
  class Gmail
    # An access token lives an hour; it is kept a little less, encrypted.
    TOKEN_MARGIN = 5.minutes

    def initialize(mailbox)
      @mailbox = mailbox
    end

    def profile = get("profile")

    # { "threads" => [{ "id" }], "nextPageToken" }, newest first, without trash and spam.
    def threads(page_token: nil, query: nil, limit: 100)
      get("threads", { maxResults: limit, pageToken: page_token, q: query }.compact)
    end

    # The whole conversation, or nil when Gmail no longer has it.
    def thread(id) = found { get("threads/#{id}", format: "full") }

    def message(id) = get("messages/#{id}", format: "full")

    def history(start_id, page_token: nil)
      get("history", { startHistoryId: start_id, maxResults: 500, pageToken: page_token }.compact)
    end

    # Archived, or back in the inbox: what the team decided, for those who stay in Gmail.
    def move_thread(id, inbox:)
      post("threads/#{id}/modify", inbox ? { addLabelIds: [ "INBOX" ] } : { removeLabelIds: [ "INBOX" ] })
    end

    # Up to a thousand emails at once.
    def modify_messages(ids, add: [], remove: [])
      post("messages/batchModify", { ids: ids, addLabelIds: add, removeLabelIds: remove }.compact_blank)
    end

    def label_id(name) = Array(get("labels")["labels"]).find { |l| l["name"].casecmp?(name) }&.fetch("id")
    def create_label(name) = post("labels", { name: name, labelListVisibility: "labelShow", messageListVisibility: "show" }).fetch("id")

    # A few headers of an email, without what it says.
    def headers(id, names) = get("messages/#{id}", format: "metadata", metadataHeaders: names)

    # An email exactly as it was received, files included.
    def raw(id) = MessageParser.decode(get("messages/#{id}", format: "raw")["raw"])

    # Places an email in this mailbox, at its own date, without sending it.
    def insert(message, labels:, thread_id: nil)
      with_token do |token|
        Mailboxes.http.post_email("#{Config::UPLOAD_URL}/messages", message, { labelIds: labels, threadId: thread_id }.compact,
                                  params: { internalDateSource: "dateHeader" }, bearer: token)
      end
    end

    # Thirty days in the trash before Gmail erases it.
    def trash_message(id) = post("messages/#{id}/trash", {})

    def trash_thread(id) = post("threads/#{id}/trash", {})
    def report_spam(id) = post("threads/#{id}/modify", { addLabelIds: [ "SPAM" ], removeLabelIds: [ "INBOX" ] })

    # Out of the trash and of the spam, in the inbox or archived.
    def restore_thread(id, inbox:)
      post("threads/#{id}/untrash", {})
      post("threads/#{id}/modify", inbox ? { addLabelIds: [ "INBOX" ], removeLabelIds: [ "SPAM" ] } : { removeLabelIds: %w[SPAM INBOX] })
    end

    # Hands over a whole email. { "id", "threadId" }.
    def send_message(message, thread_id: nil)
      with_token { |token| Mailboxes.http.post_email("#{Config::UPLOAD_URL}/messages/send", message, { threadId: thread_id }.compact, bearer: token) }
    end

    # { "drafts" => [{ "id", "message" => { "id", "threadId" } }], "nextPageToken" }
    def drafts(page_token: nil, query: nil, limit: 100)
      get("drafts", { maxResults: limit, pageToken: page_token, q: query }.compact)
    end

    # { "id", "message" }, or nil when Gmail no longer has it.
    def draft(id, format: "full") = found { get("drafts/#{id}", format: format) }

    # Another email in its place: the answer holds its new id.
    def update_draft(id, message, thread_id: nil)
      with_token do |token|
        Mailboxes.http.post_email("#{Config::UPLOAD_URL}/drafts/#{id}", message, { message: { threadId: thread_id }.compact }, bearer: token, verb: :put)
      end
    end

    # For good: Gmail has no trash for drafts.
    def delete_draft(id) = found { with_token { |token| Mailboxes.http.delete("#{Config::API_URL}/drafts/#{id}", bearer: token) } }

    # The name Gmail shows on what this mailbox sends.
    def sender_name
      Array(get("settings/sendAs")["sendAs"]).find { |s| s["isPrimary"] }&.fetch("displayName", nil).presence
    end

    # The bytes of an attachment, or of a very long body.
    def attachment(message_id, attachment_id)
      MessageParser.decode(get("messages/#{message_id}/attachments/#{attachment_id}")["data"])
    end

    private

    def found
      yield
    rescue ApiError => e
      raise unless e.not_found?

      nil
    end

    def get(path, params = {})
      with_token { |token| Mailboxes.http.get("#{Config::API_URL}/#{path}", params, bearer: token) }
    end

    def post(path, body)
      with_token { |token| Mailboxes.http.post("#{Config::API_URL}/#{path}", body, bearer: token) }
    end

    # A refused access token is thrown away and asked for again once.
    def with_token
      retried = false
      begin
        yield access_token
      rescue ApiError => e
        raise if retried || e.http_status != 401

        retried = true
        Rails.cache.delete(cache_key)
        retry
      end
    end

    def access_token
      cached = Vault.decrypt(Rails.cache.read(cache_key))
      return cached if cached

      refresh_token = @mailbox.refresh_token
      raise ApiError.new("no token for this mailbox", code: "invalid_grant") if refresh_token.blank?

      answer = Mailboxes.http.post_form(Config::TOKEN_URL, "grant_type" => "refresh_token", "refresh_token" => refresh_token,
                                                           "client_id" => Config.client_id, "client_secret" => Config.client_secret)
      token = answer.fetch("access_token")
      lifetime = answer["expires_in"].to_i.seconds - TOKEN_MARGIN
      Rails.cache.write(cache_key, Vault.encrypt(token), expires_in: lifetime) if lifetime.positive?
      token
    end

    # Tied to the token itself: a reconnected mailbox never reuses the old one.
    def cache_key
      "mailboxes/#{@mailbox.id}/access_token/#{Digest::SHA256.hexdigest(@mailbox.encrypted_refresh_token.to_s).first(16)}"
    end
  end
end
