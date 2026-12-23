# A Gmail in memory for the tests: it answers what `Mailboxes::Transport` would,
# in the shape of Google's documentation. No test ever calls Google.
#
#   gmail = FakeGmail.new("wallonie@exemple.org")
#   gmail.deliver(thread: "t1", from: "Hélène <helene@ecole.exemple.org>", subject: "Bonjour", text: "…")
#   Mailboxes.transport = gmail
class FakeGmail
  API = Mailboxes::Config::API_URL

  attr_reader :address, :requests, :posts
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
              labels: %w[INBOX UNREAD], at: Time.current, headers: {}, attachments: [], id: "m#{@messages.size + 1}")
    parts = [ body_part("0", "text/plain", text) ]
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
    case path
    when "settings/sendAs" then { "sendAs" => [ { "sendAsEmail" => address, "displayName" => sender_name.to_s, "isPrimary" => true } ] }
    when "profile" then { "emailAddress" => address, "historyId" => @log.size.to_s, "threadsTotal" => thread_ids.size }
    when "threads" then list(params)
    when "history" then history(params)
    when %r{\Athreads/(.+)\z}
      found = thread_messages($1)
      not_found if found.empty?
      { "id" => $1, "messages" => found }
    when %r{\Amessages/([^/]+)/attachments/(.+)\z} then { "data" => encode("bytes of #{$2}") }
    when %r{\Amessages/([^/]+)\z} then @messages[$1] || not_found
    else raise "unexpected #{path}"
    end
  end

  def post(url, body, bearer:)
    raise "no token" if bearer.blank?

    path = url.delete_prefix("#{API}/")
    @posts << [ path, body ]
    case path
    when %r{\Athreads/(.+)/modify\z}
      found = thread_messages($1)
      not_found if found.empty?
      found.each do |m|
        add_labels(m["id"], *body[:addLabelIds]) if body[:addLabelIds]
        remove_labels(m["id"], *body[:removeLabelIds]) if body[:removeLabelIds]
      end
      { "id" => $1 }
    else raise "unexpected POST #{path}"
    end
  end

  # The email as Gmail would receive it, kept in `sent` for the tests to open.
  def post_email(_url, message, metadata, bearer:)
    raise "no token" if bearer.blank?
    raise sending_error if sending_error

    email = Mail.new(message)
    (@sent ||= []) << email
    text = (email.text_part || email.parts.first&.text_part || email).decoded.force_encoding("UTF-8")
    id = deliver(thread: metadata[:threadId] || "new#{@sent.size}", from: email[:from].decoded, to: email[:to].decoded, subject: email.subject, text: text, labels: %w[SENT])
    { "id" => id, "threadId" => message(id)["threadId"], "labelIds" => %w[SENT] }
  end

  def sent = @sent || []

  private

  def list(params)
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
    @log << { "id" => (@log.size + 1).to_s, kind => [ { "message" => { "id" => id, "threadId" => @messages[id]["threadId"] } }.merge(extra) ] }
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
