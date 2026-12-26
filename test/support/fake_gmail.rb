# A Gmail in memory for the tests: it answers what `Mailboxes::Transport` would,
# in the shape of Google's documentation. No test ever calls Google.
#
#   gmail = FakeGmail.new("wallonie@exemple.org")
#   gmail.deliver(thread: "t1", from: "Hélène <helene@ecole.exemple.org>", subject: "Bonjour", text: "…")
#   Mailboxes.transport = gmail
class FakeGmail
  API = Mailboxes::Config::API_URL

  attr_reader :address, :requests, :posts
  # What `get` answers instead: { "threads/t1" => an error }, or any path with nil.
  attr_accessor :refusals
  attr_accessor :sending_error, :sender_name
  attr_accessor :scope, :dead, :history_floor, :refresh_token

  def initialize(address = "wallonie@exemple.org")
    @address = address
    @scope = "openid #{Mailboxes::Config::SCOPE}"
    @refresh_token = "1//fake"
    @messages = {}
    @log = []
    @requests = []
    @posts = []
    @history_floor = 0
  end

  # A received email by default; `labels: %w[SENT]` for one sent from Gmail.
  def deliver(thread:, from: "Hélène Marchal <helene@ecole.exemple.org>", to: address, subject: "Bonjour", text: "Bonjour à tous", html: nil,
              labels: %w[INBOX UNREAD], at: Time.current, headers: {}, attachments: [], calendar: nil, id: "m#{@messages.size + 1}")
    parts = [ body_part("0", "text/plain", text) ]
    # An invitation travels twice: read by calendars, and as a file.
    if calendar
      parts << body_part("90", "text/calendar", calendar).tap { |p| p["headers"][0]["value"] += "; method=#{calendar[/METHOD:(\w+)/, 1]}" }
      parts << attachment_part("91", filename: "invite.ics", type: "application/ics")
    end
    parts << body_part("1", "text/html", html) if html
    attachments.each_with_index { |a, i| parts << attachment_part((i + 2).to_s, **a) }
    all = { "From" => from, "To" => to, "Subject" => subject, "Message-ID" => "<#{id}@exemple.org>" }.merge(headers)
    @messages[id] = {
      "id" => id, "threadId" => thread, "labelIds" => labels.dup, "snippet" => CGI.escapeHTML(text.squish.truncate(120)),
      "internalDate" => (at.to_f * 1000).to_i.to_s,
      "payload" => { "mimeType" => "multipart/mixed", "headers" => all.map { |n, v| { "name" => n, "value" => v } }, "parts" => parts }
    }
    log("messagesAdded", id)
    id
  end

  # A draft someone leaves in Gmail, or writes again: another email in its place.
  def draft(id = "d#{drafts.size + 1}", thread: nil, **email)
    purge(drafts[id]) if drafts[id]
    drafts[id] = deliver(thread: thread || "draft-#{id}", from: address, labels: %w[DRAFT], id: "dm#{@log.size + 1}", **email)
    id
  end

  def drop_draft(id) = purge(drafts.delete(id) || not_found)
  def drafts = @drafts ||= {}

  def add_labels(id, *labels) = relabel(id, "labelsAdded", labels) { |now| now | labels }
  def remove_labels(id, *labels) = relabel(id, "labelsRemoved", labels) { |now| now - labels }
  def archive(thread) = thread_messages(thread).each { |m| remove_labels(m["id"], "INBOX") }
  def message(id) = @messages.fetch(id)
  def labels(id) = message(id)["labelIds"]

  def purge(id)
    log("messagesDeleted", id)
    @messages.delete(id)
  end

  # ── What the transport answers ──────────────────────────────────────────────

  def post_form(_url, params)
    raise Mailboxes::ApiError.new("400 Token has been expired or revoked", code: "invalid_grant", http_status: 400) if dead

    { "access_token" => "access", "expires_in" => 3599, "scope" => scope }.tap { |a| a["refresh_token"] = refresh_token if params["grant_type"] == "authorization_code" }
  end

  def get(url, params = {}, bearer:)
    raise "no token" if bearer.blank?

    path = url.delete_prefix("#{API}/")
    @requests << path
    (refusals&.dig(path) || refusals&.dig(nil))&.then { |error| raise error }
    case path
    when "settings/sendAs" then { "sendAs" => [ { "sendAsEmail" => address, "displayName" => sender_name.to_s, "isPrimary" => true } ] }
    when "profile" then { "emailAddress" => address, "historyId" => @log.size.to_s, "threadsTotal" => thread_ids.size }
    when "threads" then list(params)
    when "labels" then { "labels" => label_names.map { |id, name| { "id" => id, "name" => name } } }
    when "history" then history(params)
    when "drafts" then { "drafts" => drafts.map { |id, email| { "id" => id, "message" => { "id" => email, "threadId" => message(email)["threadId"] } } } }
    when %r{\Adrafts/(.+)\z} then { "id" => $1, "message" => message(drafts[$1] || not_found) }
    when %r{\Athreads/(.+)\z}
      found = thread_messages($1)
      not_found if found.empty?
      { "id" => $1, "messages" => found }
    when %r{\Amessages/([^/]+)\z}
      found = @messages[$1] || not_found
      params[:format] == "raw" ? { "id" => $1, "raw" => encode("raw:" + JSON.generate(found)) } : found
    when %r{\Amessages/([^/]+)/attachments/(.+)\z} then { "data" => encode("bytes of #{$2}") }
    else raise "unexpected #{path}"
    end
  end

  def post(url, body, bearer:)
    raise "no token" if bearer.blank?

    path = url.delete_prefix("#{API}/")
    @posts << [ path, body ]
    case path
    when "labels"
      label_names["L#{label_names.size + 1}"] = body[:name]
      { "id" => "L#{label_names.size}" }
    when "messages/batchModify"
      raise Mailboxes::ApiError.new("400 Invalid label", code: "invalidArgument", http_status: 400) unless (Array(body[:addLabelIds]) - %w[INBOX] - label_names.keys).empty?

      (body[:ids] & @messages.keys).each do |id|
        gone = Array(body[:removeLabelIds]) & labels(id)
        added = Array(body[:addLabelIds]) - labels(id)
        remove_labels(id, *gone) if gone.any?
        add_labels(id, *added) if added.any?
      end
      {}
    when %r{\Athreads/(.+)/modify\z}
      found = thread_messages($1)
      not_found if found.empty?
      found.each do |m|
        add_labels(m["id"], *body[:addLabelIds]) if body[:addLabelIds]
        remove_labels(m["id"], *body[:removeLabelIds]) if body[:removeLabelIds]
      end
      { "id" => $1 }
    when %r{\Athreads/(.+)/(trash|untrash)\z}
      found = thread_messages($1)
      not_found if found.empty?
      found.each { |m| $2 == "trash" ? (remove_labels(m["id"], "INBOX") && add_labels(m["id"], "TRASH")) : remove_labels(m["id"], "TRASH") }
      { "id" => $1 }
    when %r{\Amessages/(.+)/trash\z}
      not_found unless @messages.key?($1)
      @messages[$1]["labelIds"] -= [ "INBOX" ]
      add_labels($1, "TRASH")
      { "id" => $1 }
    else raise "unexpected POST #{path}"
    end
  end

  def delete(url, bearer:)
    raise "no token" if bearer.blank?

    drop_draft(url[%r{/drafts/([^/]+)\z}, 1])
    {}
  end

  # The email as Gmail would receive it, kept in `sent` for the tests to open.
  def post_email(url, message, metadata, bearer:, params: {}, verb: :post)
    raise "no token" if bearer.blank?
    return rewrite(url[%r{/drafts/(.+)\z}, 1], Mail.new(message), metadata.dig(:message, :threadId)) if verb == :put
    return insert(message, metadata, params) if url.end_with?("/messages")
    raise sending_error if sending_error

    email = Mail.new(message)
    (@sent ||= []) << email
    text = (email.text_part || email.parts.first&.text_part || email).decoded.force_encoding("UTF-8")
    id = deliver(thread: metadata[:threadId] || "new#{@sent.size}", from: email[:from].decoded, to: email[:to]&.decoded.to_s, headers: hidden(email), subject: email.subject, text: text, labels: %w[SENT])
    { "id" => id, "threadId" => message(id)["threadId"], "labelIds" => %w[SENT] }
  end

  def sent = @sent || []
  def label_names = @label_names ||= {}
  def inserted = @inserted || []
  # What each next `insert` answers: an error, or nil when it goes well.
  attr_accessor :insert_errors

  private

  # Gmail keeps it on our side only.
  def hidden(email) = email[:bcc] ? { "Bcc" => email[:bcc].decoded } : {}

  def rewrite(id, email, thread)
    not_found unless drafts.key?(id)
    both = email.text_part ? email : email.parts.first
    draft(id, thread: thread, html: both.html_part.decoded.force_encoding("UTF-8"), to: email[:to]&.decoded.to_s, headers: hidden(email), subject: email.subject, text: both.text_part.decoded.force_encoding("UTF-8"))
    { "id" => id, "message" => { "id" => drafts[id] } }
  end

  # `messages.insert`: the same email, under another id, at its own date.
  def insert(message, metadata, params)
    raise "at its own date" unless params == { internalDateSource: "dateHeader" }
    insert_errors&.shift&.then { |error| raise error }

    id = "#{address[/\A./]}#{@messages.size + 1}"
    thread = metadata[:threadId] || "in-#{id}"
    @messages[id] = JSON.parse(message.dup.force_encoding("UTF-8").delete_prefix("raw:")).merge("id" => id, "threadId" => thread, "labelIds" => metadata[:labelIds])
    (@inserted ||= []) << id
    log("messagesAdded", id)
    { "id" => id, "threadId" => thread, "labelIds" => metadata[:labelIds] }
  end

  def list(params)
    if params[:q].to_s.include?("rfc822msgid:")
      wanted = params[:q].scan(/rfc822msgid:(\S+)/).flatten
      found = @messages.values.select { |m| !m["labelIds"].include?("TRASH") && wanted.include?(m["payload"]["headers"].find { |h| h["name"] == "Message-ID" }["value"].delete("<>")) }
      return { "threads" => found.map { |m| { "id" => m["threadId"] } }.uniq }
    end

    since = params[:q].to_s[/after:(\d+)/, 1].to_i * 1000
    ids = thread_ids.select { |t| thread_messages(t).any? { |m| m["internalDate"].to_i >= since && !m["labelIds"].intersect?(%w[TRASH SPAM]) } }
    from = params[:pageToken].to_i
    page = ids[from, params[:maxResults]] || []
    { "threads" => page.map { |id| { "id" => id } } }.tap do |answer|
      answer["nextPageToken"] = (from + page.size).to_s if from + page.size < ids.size
    end
  end

  def history(params)
    not_found if params[:startHistoryId].to_i < history_floor

    { "history" => @log.drop(params[:startHistoryId].to_i), "historyId" => @log.size.to_s }
  end

  def thread_ids = @messages.values.sort_by { |m| -m["internalDate"].to_i }.map { |m| m["threadId"] }.uniq
  def thread_messages(id) = @messages.values.select { |m| m["threadId"] == id }.sort_by { |m| m["internalDate"].to_i }
  def not_found = raise(Mailboxes::ApiError.new("404 Requested entity was not found.", code: "notFound", http_status: 404))

  def log(kind, id, extra = {})
    @log << { "id" => (@log.size + 1).to_s, kind => [ { "message" => { "id" => id, "threadId" => @messages[id]["threadId"], "labelIds" => @messages[id]["labelIds"].dup } }.merge(extra) ] }
  end

  def relabel(id, kind, labels)
    message(id)["labelIds"] = yield(labels(id))
    log(kind, id, "labelIds" => labels)
  end

  def body_part(part_id, type, text)
    { "partId" => part_id, "mimeType" => type, "filename" => "", "headers" => [ { "name" => "Content-Type", "value" => "#{type}; charset=utf-8" } ],
      "body" => { "size" => text.bytesize, "data" => encode(text) } }
  end

  def attachment_part(part_id, filename:, type: "application/pdf", size: 1200, content_id: nil)
    headers = [ { "name" => "Content-Disposition", "value" => content_id ? "inline" : "attachment; filename=\"#{filename}\"" } ]
    headers << { "name" => "Content-ID", "value" => "<#{content_id}>" } if content_id
    { "partId" => part_id, "mimeType" => type, "filename" => filename, "headers" => headers, "body" => { "size" => size, "attachmentId" => "att-#{part_id}" } }
  end

  def encode(text) = Base64.urlsafe_encode64(text, padding: false)
end

# Several mailboxes at once: each call goes to the one its token opens.
class FakeGoogle
  def initialize(*boxes) = @boxes = boxes.index_by { |b| "1//#{b.address}" }

  def post_form(url, params)
    box = @boxes.fetch(params["refresh_token"])
    box.post_form(url, params).merge("access_token" => params["refresh_token"])
  end

  %i[get post delete post_email].each { |name| define_method(name) { |*args, bearer:, **rest| @boxes.fetch(bearer).public_send(name, *args, bearer: bearer, **rest) } }
end
