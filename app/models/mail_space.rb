# The Mail space as one person sees it in one hub (Michael, 2026-12-23): what is
# theirs across every mailbox, what nobody has taken, each mailbox, what was
# sent, and the search. The Mail lens opens all the shared mailboxes of the hub.
# One's personal mailbox stands apart: nobody is given anything in it, nothing is
# commented there, and it stays shut (`private: false`) when someone borrows the
# account.
class MailSpace
  VIEWS = %w[mine unassigned sent mailbox search newsletters bin].freeze
  PAGE = 40
  RECIPIENTS = 8

  # Who opens the Mail lens of a hub. Nova is no one to give a conversation to.
  def self.people_of(hub)
    User.where(id: InterfaceGrant.for_interface("mail").where(hub: hub).select(:user_id)).where.not(kind: "ai").par_nom
  end

  def self.person(user) = { id: user.id, name: user.full_name, short_name: user.display_name }

  def initialize(user:, hub:, private: false)
    @user = user
    @hub = hub
    @private = private
  end

  # Those of the team.
  def mailboxes = @hub.mailboxes.confirmed.ordered
  # Theirs, or nil.
  def personal_mailbox = @private ? @hub.personal_mailboxes.find_by(owner: @user) : nil
  # Every mailbox this person opens.
  def open_mailboxes = Mailbox.where(id: @hub.mailboxes.confirmed.select(:id)).or(Mailbox.where(id: personal_mailbox&.id))
  def conversations = MailConversation.visible.where(mailbox_id: open_mailboxes.select(:id))
  # What was thrown away, or taken for spam, in the last thirty days.
  def binned = MailConversation.binned.where(mailbox_id: open_mailboxes.select(:id))
  # What one may open.
  def readable = conversations.or(MailConversation.where(id: binned.select(:id)))
  def messages = MailMessage.visible.where(mail_conversation_id: conversations.select(:id))
  # Those whose files one may open: what is in the trash too, never a spam.
  def messages_with_files = messages.or(MailMessage.where(mail_conversation_id: binned.where(bin: "trash").select(:id)))
  def people = self.class.people_of(@hub)
  # The emails of the team that a colleague reads before they leave.
  def reviews
    shared = mailboxes.unscope(:order).select(:id)
    MailReview.where(mailbox_id: shared).or(MailReview.where(mail_conversation_id: MailConversation.visible.where(mailbox_id: shared).select(:id)))
  end

  # Not those of a conversation that has gone to the trash.
  def drafts
    boxes = open_mailboxes.select(:id)
    MailDraft.where(mailbox_id: boxes).or(MailDraft.where(mail_conversation_id: MailConversation.visible.where(mailbox_id: boxes).select(:id)))
  end

  # The left column: the mailboxes and how much waits in each.
  def overview
    waiting = conversations.at_work.where(status: "to_handle")
    by_mailbox = waiting.group(:mailbox_id).count
    {
      me: @user.id,
      counts: { mine: waiting.where(assignee: @user).count, unassigned: unassigned(waiting).count, newsletters: new_issues.count, reviews: reviews.standing.awaiting(@user).count },
      mailboxes: mailboxes.map { |m| entry(m, by_mailbox) },
      # nil: none yet, and `can_connect` says whether one may be connected.
      personal: { can_connect: @private && Mailboxes::Config.available?, mailbox: personal_mailbox&.then { |m| entry(m, by_mailbox) } },
      # Whoever corrects a colleague's email finds their signature under it.
      people: signed_people,
      # Whom to call for a summary or a draft, nil when she is not set up.
      nova: MailNova.available? ? self.class.person(User.nova) : nil,
      # What I wrote and did not leave, wherever it was written.
      stopped: deliveries(MailDelivery.stopped.where(author: @user, mailbox_id: open_mailboxes.select(:id))),
      # What I give a colleague to read, or they give me.
      reviews: reviews.standing.of(@user).with_attached_files.includes(:author, :reviewer, :mailbox, mail_conversation: :mailbox).order(updated_at: :desc, id: :desc).map { |r| review(r) },
      # What waits to be read again and sent.
      drafts: drafts.standing.recent_first.map { |d| MailDraftResource.new(d).as_json },
      # What leaves later, whoever wrote it: it stands above what was sent.
      scheduled: deliveries(MailDelivery.waiting_for_their_hour.where(mailbox_id: open_mailboxes.select(:id)))
    }
  end

  def deliveries(scope)
    scope.pending.with_attached_files.includes(:author, :mail_review, :mail_draft, :forwards).order(:created_at, :id).map { |d| MailDeliveryResource.new(d, viewer: @user).as_json }
  end

  def review(review) = MailReviewResource.new(review, viewer: @user).as_json

  def presences(conversation)
    conversation.presences.alive.where.not(user: @user).includes(:user).order(:id).map { |p| self.class.person(p.user).merge(writing: p.writing) }
  end

  # Of a conversation, or of a review.
  def comments(place)
    place.comments.includes(:creator).order(:created_at, :id).map { |c| MailCommentResource.new(c, viewer: @user).as_json }
  end

  # What Nova has prepared, as long as it answers the last email.
  def nova_draft(conversation)
    draft = conversation.nova_draft
    draft && draft.current? ? MailNovaDraftResource.new(draft).as_json : nil
  end

  # The conversations a search finds, newest first.
  def matching(query, limit:) = found(MailSearch.new(query: query)).order(last_message_at: :desc).limit(limit)

  # « Transféré par Camille depuis Wallonie »
  def transfers(conversation)
    conversation.transfers.where.not(status: "cancelled").includes(:author, :from_mailbox, :to_mailbox).order(:id).map do |t|
      { id: t.id, status: t.status, at: t.created_at.iso8601, author: t.author && self.class.person(t.author),
        # A personal mailbox is known by nobody but its owner.
        from: t.from_mailbox.personal? ? nil : t.from_mailbox.name, to: t.to_mailbox.personal? ? nil : t.to_mailbox.name }
    end
  end

  # « Camille a fait suivre cet email à Odile »: what left with one of its emails,
  # in a conversation this person opens.
  def forwards(conversation)
    messages.where(forwards_id: conversation.messages.select(:id)).includes(:author).order(:sent_at, :id).map do |m|
      { id: m.id, message_id: m.forwards_id, conversation_id: m.mail_conversation_id, at: m.sent_at.iso8601, author: m.author && self.class.person(m.author), to: m.to_people, cc: m.cc_people, bcc: m.bcc_people }
    end
  end

  # What was created from it, that this person may open.
  def tasks(conversation)
    conversation.tasks.visible_to(@user, @hub).includes(:author, :personal_reminder, recording: %i[recordable bucket parent]).order(:id).map { |t| task(t) }
  end

  def task(made)
    { id: made.id, title: made.title, done: made.done?, url: made.path, place: made.place, at: made.created_at.iso8601, author: made.author && self.class.person(made.author) }
  end

  # The letters filed, for the filter: [{id, name, issues}].
  def newsletters
    issues = conversations.issues.group(:mail_newsletter_id).count
    MailNewsletter.where(id: issues.keys).sort_by { |n| I18n.transliterate(n.name).downcase }.map { |n| { id: n.id, name: n.name, issues: issues[n.id] } }
  end

  # What an issue says of its letter.
  def newsletter(conversation)
    n = conversation.newsletter or return nil

    issues = n.conversations.visible.issues
    {
      id: n.id, name: n.name, issues: issues.count, since: issues.minimum(:last_message_at)&.iso8601,
      received_in: Mailbox.where(id: [ conversation.mailbox_id, *conversation.twins.visible.pluck(:mailbox_id) ]).ordered.pluck(:name),
      filed: { at: n.created_at.iso8601, by: n.author && self.class.person(n.author) },
      unsubscribe: n.unsubscription.ways,
      unsubscribed: n.unsubscribed_at && { at: n.unsubscribed_at.iso8601, by: n.unsubscribed_by && self.class.person(n.unsubscribed_by) }
    }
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

  # Who wrote the emails a search finds, for its filter.
  def senders(search, typed: nil, mailbox_id: nil)
    within = mailbox_id.present? ? messages.where(mail_conversation_id: conversations.where(mailbox_id: open_mailboxes.find(mailbox_id).id).select(:id)) : messages
    search.senders(within, typed)
  end

  # One page of a view, newest first: { conversations:, next: }. `commented` and
  # `newsletter_id` only sort the newsletters, `spam` the trash; `search` is a
  # MailSearch.
  def list(view:, status: "to_handle", mailbox_id: nil, search: MailSearch.new, before: nil, commented: false, newsletter_id: nil, spam: false)
    date = { "sent" => :last_outbound_at, "bin" => :binned_at }.fetch(view, :last_message_at)
    scope = view == "bin" ? binned.where(bin: spam ? "spam" : "trash") : in_view(view, status, mailbox_id, search)
    scope = scope.where(issue_of_id: nil).where.not(date => nil)
    if view == "newsletters"
      scope = scope.where(id: MailComment.select(:mail_conversation_id)) if commented
      scope = scope.where(mail_newsletter_id: newsletter_id) if newsletter_id.present?
    end
    if (time, id = cursor(before))
      scope = scope.where("(date_trunc('milliseconds', mail_conversations.#{date}), mail_conversations.id) < (?, ?)", time, id)
    end
    rows = scope.includes(:mailbox, :assignee, :newsletter, :scheduled_delivery, :binned_by).order(Arel.sql("date_trunc('milliseconds', mail_conversations.#{date}) DESC, mail_conversations.id DESC")).limit(PAGE + 1).to_a
    page = rows.first(PAGE)
    { conversations: present(page, date: view == "bin" ? :last_message_at : date), next: rows.size > PAGE ? "#{page.last[date].utc.iso8601(3)}_#{page.last.id}" : nil }
  end

  def present(rows, date: :last_message_at)
    read_at = MailRead.where(user: @user, mail_conversation_id: rows.map(&:id)).pluck(:mail_conversation_id, :read_at).to_h
    comments = MailComment.where(mail_conversation_id: rows.map(&:id)).group(:mail_conversation_id).count
    bookmarked = Bookmark.where(user: @user, bookmarkable_type: "MailConversation", bookmarkable_id: rows.map(&:id)).pluck(:bookmarkable_id).to_set
    rows.map { |c| row(c, read_at[c.id], date).merge(comments_count: comments.fetch(c.id, 0), bookmarked: bookmarked.include?(c.id)) }
  end

  private

  def signed_people
    signatures = MailSignature.where(hub: @hub).pluck(:user_id, :body).to_h
    people.map { |u| self.class.person(u).merge(signature: signatures[u.id]) }
  end

  def entry(mailbox, to_handle)
    m = mailbox
    { id: m.id, name: m.name, color: m.color, email_address: m.email_address, status: m.status, to_handle: to_handle.fetch(m.id, 0),
      importing: m.active? && !m.import_finished?, personal: m.personal? }
  end

  # What waits for someone of the team to take it.
  def unassigned(scope) = scope.where(assignee_id: nil, mailbox_id: mailboxes.unscope(:order).select(:id))

  # « Non lu » only speaks of what waits for someone: thousands of imported
  # conversations are done, none of them is news.
  def row(conversation, read_at, date)
    c = conversation
    {
      id: c.id, subject: c.subject, snippet: c.snippet, status: c.status, waiting_until: c.waiting_until&.iso8601, scheduled_at: c.scheduled_delivery&.send_at&.iso8601,
      correspondent: { name: c.correspondent_name, email: c.correspondent_email },
      mailbox: { id: c.mailbox_id, name: c.mailbox.name, color: c.mailbox.color, email_address: c.mailbox.email_address, personal: c.mailbox.personal? },
      assignee: c.assignee && self.class.person(c.assignee),
      messages_count: c.messages_count, has_attachments: c.has_attachments, moving: c.moving?, at: c[date]&.iso8601,
      newsletter: c.mail_newsletter_id,
      bin: c.binned? ? { as: c.bin, at: c.binned_at.iso8601, by: c.binned_by && self.class.person(c.binned_by), erased_at: c.erased_at.iso8601 } : nil,
      unread: !c.binned? && (c.newsletter ? news?(c) : c.to_handle?) && (read_at.nil? || (c.last_inbound_at.present? && read_at < c.last_inbound_at))
    }
  end

  # An issue is news when it came after the letter was filed, and not long ago.
  def news?(issue) = issue.last_message_at.present? && issue.last_message_at > [ issue.newsletter.created_at, MailNewsletter::NEWS.ago ].max

  def new_issues
    conversations.issues.joins(:newsletter).where("mail_conversations.last_message_at > GREATEST(mail_newsletters.created_at, ?)", MailNewsletter::NEWS.ago)
                 .where("NOT EXISTS (SELECT 1 FROM mail_reads r WHERE r.mail_conversation_id = mail_conversations.id AND r.user_id = ? " \
                        "AND (mail_conversations.last_inbound_at IS NULL OR r.read_at >= mail_conversations.last_inbound_at))", @user.id)
  end

  def in_view(view, status, mailbox_id, search)
    status = "to_handle" unless MailConversation::STATUSES.include?(status)
    case view
    when "newsletters" then conversations.issues
    when "unassigned" then unassigned(conversations.at_work.where(status: status))
    when "mailbox" then conversations.at_work.where(mailbox_id: open_mailboxes.find(mailbox_id).id, status: status)
    when "sent" then conversations
    when "search" then found(search, mailbox_id)
    else conversations.at_work.where(assignee: @user, status: status)
    end
  end

  # A mailbox alone is enough to ask for: everything it holds, whatever its status.
  def found(search, mailbox_id = nil)
    within = mailbox_id.present? ? conversations.where(mailbox_id: open_mailboxes.find(mailbox_id).id) : conversations
    return mailbox_id.present? && !search.lost? ? within : conversations.none unless search.asked?

    within.where(id: search.among(messages).select(:mail_conversation_id))
  end

  def cursor(before)
    time, id = before.to_s.split("_", 2)
    [ Time.iso8601(time), Integer(id) ] if id
  rescue ArgumentError
    nil
  end
end
