# An email written in the Mail space, from « Envoyer » until it stands in its
# conversation. It leaves on its own after `UNDO`; `Mailboxes::Sending` does it.
class MailDelivery < ApplicationRecord
  # scheduled  leaves at the hour its author chose
  # queued     leaves at `send_at`, its author can still take it back
  # sending    being handed to Gmail
  # sent       gone; `filed_at` once it stands in its conversation
  # held       not sent: the conversation moved on while it was being written
  # failed     not sent, or Google never said; `problem` tells which
  # cancelled  taken back
  STATUSES = %w[scheduled queued sending sent held failed cancelled].freeze
  PROBLEMS = %w[not_sent unsure access_lost refused original_gone].freeze

  UNDO = 10.seconds
  # Gmail takes 25 MB once encoded, which adds a third.
  FILES_MAX = 18.megabytes
  # What Gmail takes in one email, hidden ones included.
  RECIPIENTS_MAX = 500
  LATEST = 1.year
  # The files are in Gmail by then.
  KEPT = 3.days

  belongs_to :mailbox
  belongs_to :mail_conversation, optional: true
  belongs_to :author, class_name: "User", optional: true
  belongs_to :last_seen, class_name: "MailMessage", optional: true
  # The review it comes out of.
  belongs_to :mail_review, optional: true
  # The draft it comes out of, there again when it is taken back.
  belongs_to :mail_draft, optional: true
  # « Faire suivre »: the email it carries to someone else, in a conversation of its own.
  belongs_to :forwards, class_name: "MailMessage", optional: true
  has_many_attached :files

  validates :body_text, presence: true, unless: :forwards_id
  validates :status, inclusion: { in: STATUSES }
  validates :then_status, inclusion: { in: %w[done waiting] }

  # What a colleague must still see: on its way, or stopped.
  scope :pending, -> { where(status: %w[scheduled queued sending held failed]).or(where(status: "sent", filed_at: nil)) }
  # Leaving, or gone and not yet in its conversation.
  scope :on_the_way, -> { where(status: %w[queued sending]).or(where(status: "sent", filed_at: nil)) }
  scope :waiting_for_their_hour, -> { where(status: "scheduled").order(:send_at, :id) }
  scope :stopped, -> { where(status: %w[held failed]) }
  scope :finished, -> { where(status: "cancelled").or(where(status: "sent").where.not(filed_at: nil)) }

  STATUSES.each { |value| define_method(:"#{value}?") { status == value } }

  def queue!
    update!(status: "queued", problem: nil, send_at: UNDO.from_now)
    MailDeliveryJob.set(wait_until: send_at).perform_later(self)
  end

  # Who follows what comes back: whoever wrote it, even when a colleague sent it.
  def in_charge = mail_review&.author || author

  # Until then the conversation waits, with whoever answers it.
  def schedule!(at)
    update!(status: "scheduled", programmed: true, send_at: at)
    return if mail_conversation.nil?

    mail_conversation.update!(assignee: in_charge) if mail_conversation.assignee.nil? && !mail_conversation.personal?
    mail_conversation.change_status!("waiting")
    mail_conversation.read_by!(author) if author
  end

  # The hour has come.
  def leave!
    MailDeliveryJob.perform_later(self) if move(from: "scheduled", to: "queued")
  end

  # Someone wrote in the conversation before the hour: its author decides again.
  def self.hold_scheduled!(conversation)
    conversation.deliveries.where(status: "scheduled").find_each { |d| d.send(:move, from: "scheduled", to: "held") && d.not_sent! }
  end

  # Its author has gone since: they are told, and the conversation comes back.
  def not_sent!
    return unless programmed? && mail_conversation

    mail_conversation.change_status!("to_handle") if mail_conversation.waiting?
    MailNotice.tell(mail_conversation, kind: "mail_unsent", to: author)
  end

  # The one who takes it is the only one to send it.
  def claim! = move(from: "queued", to: "sending")
  def cancel!
    return false unless move(from: %w[scheduled queued held failed], to: "cancelled")

    mail_conversation.change_status!("to_handle") if programmed? && mail_conversation&.waiting?
    true
  end

  # Now, whatever was written since.
  def retry!
    return false unless move(from: %w[scheduled held failed], to: "cancelled")

    update!(last_seen: mail_conversation&.latest_message)
    queue!
    true
  end

  private

  def move(from:, to:)
    return false unless self.class.where(id: id, status: from).update_all(status: to, updated_at: Time.current) == 1

    reload
    true
  end
end
