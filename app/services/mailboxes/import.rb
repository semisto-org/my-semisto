module Mailboxes
  # The whole history of a mailbox (Michael, 2026-12-23), newest first, one page
  # at a time: the team works with the recent emails while the old ones arrive.
  class Import
    PAGE = 25

    def initialize(mailbox)
      @mailbox = mailbox
      @gmail = mailbox.gmail
    end

    # One page. True while there is more.
    def call
      answer = @gmail.threads(page_token: @mailbox.import_page_token, limit: PAGE)
      ids = Array(answer["threads"]).map { |t| t["id"] }
      sync = ThreadSync.new(@mailbox, gmail: @gmail)
      # What the sync already brought is up to date.
      (ids - @mailbox.conversations.where(gmail_thread_id: ids).pluck(:gmail_thread_id)).each { |id| safely { sync.call(id) } }

      following = answer["nextPageToken"].presence
      @mailbox.update!(import_page_token: following, import_count: @mailbox.import_count + ids.size, import_touched_at: Time.current,
                       import_finished_at: following ? nil : Time.current)
      following.present?
    end

    private

    def safely
      yield
    rescue ApiError
      raise
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { source: "mailboxes.import", mailbox: @mailbox.id })
    end
  end
end
