module Mailboxes
  # What changed in Gmail since last time. Costs next to nothing when nothing did.
  class HistorySync
    # Reading an email, or a personal label, changes nothing for the team.
    LABELS = %w[INBOX TRASH SPAM].freeze
    # Gmail keeps its log for about a week. Beyond, we look at recent conversations.
    OVERLAP = 1.day

    def initialize(mailbox)
      @mailbox = mailbox
      @gmail = mailbox.gmail
    end

    # Returns how many conversations were looked at.
    def call
      @drafts = @mailbox.drafts_synced_at.nil? || MailDraft.recipients_missing.exists?(gmail_mailbox: @mailbox)
      threads, history_id = changes
      sync = ThreadSync.new(@mailbox, gmail: @gmail)
      threads.each { |id| safely { sync.call(id) } }
      safely { read_in_gmail } if @mailbox.personal?
      safely { DraftsSync.new(@mailbox, gmail: @gmail).call } if @drafts
      safely { InvitationsCatchUp.new(@mailbox, gmail: @gmail).call } if @mailbox.invitations_read_at.nil?
      @mailbox.update!(history_id: history_id, synced_at: Time.current, last_error: nil)
      threads.size
    end

    private

    def changes
      return everything_recent if @mailbox.history_id.blank?

      threads = Set.new
      page = nil
      latest = @mailbox.history_id
      loop do
        answer = @gmail.history(@mailbox.history_id, page_token: page)
        Array(answer["history"]).each { |entry| threads.merge(touched(entry)) }
        latest = answer["historyId"].presence || latest
        page = answer["nextPageToken"].presence
        break if page.nil?
      end
      [ threads.to_a, latest.to_s ]
    rescue ApiError => e
      raise unless e.not_found?

      everything_recent
    end

    # My own mailbox: what I have read in Gmail no longer calls me here.
    def read_in_gmail
      @mailbox.conversations.where(gmail_thread_id: read_threads.to_a).joins(:notifications).merge(Notification.unread.where(kind: "mail_received")).distinct.each { |c| MailNotice.seen!(c, @mailbox.owner) }
    end

    def read_threads = @read_threads ||= Set.new

    def touched(entry)
      read_threads.merge(Array(entry["labelsRemoved"]).select { |c| Array(c["labelIds"]).include?("UNREAD") }.filter_map { |c| c.dig("message", "threadId") })
      moved = %w[messagesAdded messagesDeleted].flat_map { |k| Array(entry[k]) }
      @drafts ||= moved.any? { |c| Array(c.dig("message", "labelIds")).include?("DRAFT") || known_drafts.include?(c.dig("message", "id")) }
      relabelled = %w[labelsAdded labelsRemoved].flat_map { |k| Array(entry[k]) }.select { |c| Array(c["labelIds"]).intersect?(LABELS) }
      (moved + relabelled).filter_map { |c| c.dig("message", "threadId") }
    end

    def known_drafts = @known_drafts ||= MailDraft.where(gmail_mailbox: @mailbox).pluck(:gmail_message_id).to_set

    # The log's position is read BEFORE the list: nothing falls in between.
    def everything_recent
      @drafts = true
      history_id = @gmail.profile["historyId"].to_s
      since = (@mailbox.synced_at || @mailbox.created_at) - OVERLAP
      threads = []
      page = nil
      loop do
        answer = @gmail.threads(page_token: page, query: "after:#{since.to_i}")
        threads.concat(Array(answer["threads"]).map { |t| t["id"] })
        page = answer["nextPageToken"].presence
        break if page.nil?
      end
      [ threads, history_id ]
    end

    # One unreadable email never stops the mailbox. Google's refusals do: they are retried.
    def safely
      yield
    rescue ApiError
      raise
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { source: "mailboxes.sync", mailbox: @mailbox.id })
    end
  end
end
