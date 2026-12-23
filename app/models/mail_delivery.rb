# An email written in the Mail space, from « Envoyer » until it stands in its
# conversation. It leaves on its own after `UNDO`; `Mailboxes::Sending` does it.
class MailDelivery < ApplicationRecord
  # queued     leaves at `send_at`, its author can still take it back
  # sending    being handed to Gmail
  # sent       gone; `filed_at` once it stands in its conversation
  # held       not sent: the conversation moved on while it was being written
  # failed     not sent, or Google never said; `problem` tells which
  # cancelled  taken back
  STATUSES = %w[queued sending sent held failed cancelled].freeze
  PROBLEMS = %w[not_sent unsure access_lost refused].freeze

  UNDO = 10.seconds
  # Gmail takes 25 MB once encoded, which adds a third.
  FILES_MAX = 18.megabytes
  RECIPIENTS_MAX = 50
  # The files are in Gmail by then.
  KEPT = 3.days

  belongs_to :mailbox
  belongs_to :mail_conversation, optional: true
  belongs_to :author, class_name: "User", optional: true
  belongs_to :last_seen, class_name: "MailMessage", optional: true
  has_many_attached :files

  validates :body_text, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :then_status, inclusion: { in: %w[done waiting] }

  # What a colleague must still see: on its way, or stopped.
  scope :pending, -> { where(status: %w[queued sending held failed]).or(where(status: "sent", filed_at: nil)) }
  # Leaving, or gone and not yet in its conversation.
  scope :on_the_way, -> { where(status: %w[queued sending]).or(where(status: "sent", filed_at: nil)) }
  scope :stopped, -> { where(status: %w[held failed]) }
  scope :finished, -> { where(status: "cancelled").or(where(status: "sent").where.not(filed_at: nil)) }

  STATUSES.each { |value| define_method(:"#{value}?") { status == value } }

  def queue!
    update!(status: "queued", problem: nil, send_at: UNDO.from_now)
    MailDeliveryJob.set(wait_until: send_at).perform_later(self)
  end

  # The one who takes it is the only one to send it.
  def claim! = move(from: "queued", to: "sending")
  def cancel! = move(from: %w[queued held failed], to: "cancelled")

  def retry!
    return false unless move(from: %w[held failed], to: "cancelled")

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
