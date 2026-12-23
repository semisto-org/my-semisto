# The Mail space as one person sees it in one hub (Michael, 2026-12-23): what is
# theirs across every mailbox, what nobody has taken, each mailbox, what was
# sent, and the search. The Mail lens opens all the mailboxes of the hub.
class MailSpace
  VIEWS = %w[mine unassigned sent mailbox search].freeze
  PAGE = 40
  RECIPIENTS = 8
  # A search looks for the beginning of each word.
  SEARCH_WORDS_MAX = 8

  # Who opens the Mail lens of a hub, Nova aside until she can answer (lot 3).
  def self.people_of(hub)
    User.where(id: InterfaceGrant.for_interface("mail").where(hub: hub).select(:user_id)).where.not(kind: "ai").par_nom
  end

  def self.person(user) = { id: user.id, name: user.full_name, short_name: user.display_name }

  def initialize(user:, hub:)
    @user = user
    @hub = hub
  end

  def mailboxes = @hub.mailboxes.confirmed.ordered
  def conversations = MailConversation.visible.where(mailbox_id: mailboxes.unscope(:order).select(:id))
  def messages = MailMessage.visible.where(mail_conversation_id: conversations.select(:id))
  def people = self.class.people_of(@hub)

  # The left column: the mailboxes and how much waits in each.
  def overview
    waiting = conversations.where(status: "to_handle")
    by_mailbox = waiting.group(:mailbox_id).count
    {
      me: @user.id,
      counts: { mine: waiting.where(assignee: @user).count, unassigned: waiting.where(assignee_id: nil).count },
      mailboxes: mailboxes.map do |m|
        { id: m.id, name: m.name, color: m.color, email_address: m.email_address, status: m.status, to_handle: by_mailbox.fetch(m.id, 0),
          importing: m.active? && !m.import_finished? }
      end,
      people: people.map { |u| self.class.person(u) },
      # What I wrote and did not leave, wherever it was written.
      stopped: deliveries(MailDelivery.stopped.where(author: @user, mailbox_id: mailboxes.unscope(:order).select(:id)))
    }
  end

  def deliveries(scope)
    scope.pending.with_attached_files.includes(:author).order(:created_at, :id).map { |d| MailDeliveryResource.new(d, viewer: @user).as_json }
  end

  def presences(conversation)
    conversation.presences.alive.where.not(user: @user).includes(:user).order(:id).map { |p| self.class.person(p.user).merge(writing: p.writing) }
  end

  def comments(conversation)
    conversation.comments.includes(:creator).order(:created_at, :id).map { |c| MailCommentResource.new(c, viewer: @user).as_json }
  end

  # « Transféré par Camille depuis Wallonie »
  def transfers(conversation)
    conversation.transfers.where.not(status: "cancelled").includes(:author, :from_mailbox, :to_mailbox).order(:id).map do |t|
      { id: t.id, status: t.status, at: t.created_at.iso8601, author: t.author && self.class.person(t.author), from: t.from_mailbox.name, to: t.to_mailbox.name }
    end
  end

  # People we have already written with, for the address field.
  def recipients(query)
    text = ActiveRecord::Base.sanitize_sql_like(query.to_s.squish)
    return [] if text.length < 2

    conversations.where.not(correspondent_email: nil)
                 .where("unaccent(coalesce(correspondent_name, '')) ILIKE unaccent(:q) OR correspondent_email ILIKE :q", q: "%#{text}%")
                 .group(:correspondent_email).order(Arel.sql("MAX(last_message_at) DESC NULLS LAST")).limit(RECIPIENTS)
                 .pluck(:correspondent_email, Arel.sql("MAX(correspondent_name)")).map { |email, name| { name: name, email: email } }
  end

  # One page of a view, newest first: { conversations:, next: }.
  def list(view:, status: "to_handle", mailbox_id: nil, query: nil, before: nil)
    date = view == "sent" ? :last_outbound_at : :last_message_at
    scope = in_view(view, status, mailbox_id, query).where.not(date => nil)
    if (time, id = cursor(before))
      scope = scope.where("(date_trunc('milliseconds', mail_conversations.#{date}), mail_conversations.id) < (?, ?)", time, id)
    end
    rows = scope.includes(:mailbox, :assignee).order(Arel.sql("date_trunc('milliseconds', mail_conversations.#{date}) DESC, mail_conversations.id DESC")).limit(PAGE + 1).to_a
    page = rows.first(PAGE)
    { conversations: present(page, date: date), next: rows.size > PAGE ? "#{page.last[date].utc.iso8601(3)}_#{page.last.id}" : nil }
  end

  def present(rows, date: :last_message_at)
    read_at = MailRead.where(user: @user, mail_conversation_id: rows.map(&:id)).pluck(:mail_conversation_id, :read_at).to_h
    comments = MailComment.where(mail_conversation_id: rows.map(&:id)).group(:mail_conversation_id).count
    rows.map { |c| row(c, read_at[c.id], date).merge(comments_count: comments.fetch(c.id, 0)) }
  end

  private

  # « Non lu » only speaks of what waits for someone: thousands of imported
  # conversations are done, none of them is news.
  def row(conversation, read_at, date)
    c = conversation
    {
      id: c.id, subject: c.subject, snippet: c.snippet, status: c.status, waiting_until: c.waiting_until&.iso8601,
      correspondent: { name: c.correspondent_name, email: c.correspondent_email },
      mailbox: { id: c.mailbox_id, name: c.mailbox.name, color: c.mailbox.color, email_address: c.mailbox.email_address },
      assignee: c.assignee && self.class.person(c.assignee),
      messages_count: c.messages_count, has_attachments: c.has_attachments, moving: c.moving?, at: c[date]&.iso8601,
      unread: c.to_handle? && (read_at.nil? || (c.last_inbound_at.present? && read_at < c.last_inbound_at))
    }
  end

  def in_view(view, status, mailbox_id, query)
    status = "to_handle" unless MailConversation::STATUSES.include?(status)
    case view
    when "unassigned" then conversations.where(assignee_id: nil, status: status)
    when "mailbox" then conversations.where(mailbox_id: mailboxes.find(mailbox_id).id, status: status)
    when "sent" then conversations
    when "search" then search(query)
    else conversations.where(assignee: @user, status: status)
    end
  end

  def search(query)
    words = MailMessage.search_words(query).first(SEARCH_WORDS_MAX)
    return conversations.none if words.empty?

    # The words come out of `search_words`: letters and digits only.
    conversations.where(id: messages.where("mail_messages.search_vector @@ to_tsquery('simple', ?)", words.map { |w| "#{w}:*" }.join(" & "))
                                    .select(:mail_conversation_id))
  end

  def cursor(before)
    time, id = before.to_s.split("_", 2)
    [ Time.iso8601(time), Integer(id) ] if id
  rescue ArgumentError
    nil
  end
end
