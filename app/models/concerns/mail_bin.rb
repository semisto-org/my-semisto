# The trash of the Mail space (Michael, 2026-12-26: « Suppression et spam d'abord »).
#
#   bin        what the team decided: `trash`, `spam`, or nil
#   gmail_bin  where Gmail is known to hold the thread; it follows a moment later
#
# What is thrown away in Gmail itself comes here too, and so does what Gmail
# takes for spam. A new email in the conversation brings it back. Gmail erases
# after thirty days, and nothing here can do it sooner.
module MailBin
  extend ActiveSupport::Concern

  BINS = %w[trash spam].freeze
  KEPT = 30.days

  included do
    belongs_to :binned_by, class_name: "User", optional: true

    validates :bin, inclusion: { in: BINS }, allow_nil: true

    # What one may still find there.
    scope :binned, -> { where.not(bin: nil).where(binned_at: KEPT.ago..) }
    scope :bin_unsettled, -> { where("mail_conversations.bin IS DISTINCT FROM mail_conversations.gmail_bin") }
  end

  def binned? = bin.present?
  def bin_settled? = bin == gmail_bin
  def erased_at = binned_at && binned_at + KEPT

  # Out of every list at once, and of Gmail's in a few seconds. An issue received
  # in two mailboxes goes with its twins.
  def bin!(as, by:)
    copies = [ self, *twins.visible.select { |c| c.mailbox.active? } ]
    transaction do
      copies.each do |c|
        c.lock!
        c.refuse_bin!
        c.update!(bin: as, binned_at: Time.current, binned_by: by, hidden: true)
      end
      Notification.unread.where(mail_conversation_id: copies.map(&:id)).delete_all
    end
    copies.each { |c| MailBinJob.set(wait: MailBinJob::GRACE).perform_later(c) }
  end

  # Back where it was, with the status it had.
  def restore!
    copies = [ self, *twins.where.not(bin: nil) ]
    transaction do
      copies.each do |c|
        c.lock!
        raise MailConversation::Refused, "mailbox_inactive" unless c.mailbox.active? || c.gmail_bin.nil?

        # What Gmail had put away comes back whole; what it never touched is as it was.
        c.messages.update_all(hidden: false) if c.gmail_bin
        c.update!(bin: nil, binned_at: nil, binned_by: nil, hidden: false)
      end
    end
    copies.each { |c| MailBinJob.perform_later(c) unless c.bin_settled? }
  end

  # Gmail has followed.
  def in_gmail_bin!(value, in_inbox:)
    messages.update_all(hidden: true) if value
    update_columns(gmail_bin: value, in_inbox: in_inbox)
  end

  # Gmail would not: the lists say what is true there.
  def bin_as_gmail!
    return if bin_settled?

    update!(bin: gmail_bin, hidden: gmail_bin.present?, binned_at: gmail_bin && Time.current, binned_by: nil)
  end

  protected

  # Nothing leaves from a conversation in the trash, and nobody writes in it.
  def refuse_bin!
    raise MailConversation::Refused, "gone" if hidden?
    raise MailConversation::Refused, "being_moved" if moving?
    raise MailConversation::Refused, "mailbox_inactive" unless mailbox.active?
    raise MailConversation::Refused, "being_answered" if deliveries.on_the_way.exists?
    raise MailConversation::Refused, "email_scheduled" if deliveries.exists?(status: "scheduled")
    raise MailConversation::Refused, "in_review" if MailReview.standing.exists?(mail_conversation_id: id)
  end
end
