# An email that waits for a person to read it, correct it, send it or throw it
# away (Michael, 2026-12-24). It never leaves by itself.
#
#   claude  left through the API by whoever asked Claude for it
#   gmail   a draft of the mailbox's own Gmail: written there, or by Claude
#           through Google's connector. Both sides follow each other
#           (`Mailboxes::DraftsSync`, `MailDraftJob`).
#
# Whoever opens the mailbox opens its drafts. `version` tells two writers apart.
class MailDraft < ApplicationRecord
  SOURCES = %w[claude gmail].freeze
  # too_large          more than an email from here carries
  # hidden_recipients  brought here before we kept them; read again at the next sync
  GMAIL_ONLY = %w[too_large hidden_recipients].freeze
  # The time to take it back once it is thrown away.
  GRACE = 12.seconds
  # What one types reaches Gmail in one go.
  SETTLED = 10.seconds

  belongs_to :mail_conversation, optional: true
  # Of a new email; an answer follows its conversation.
  belongs_to :mailbox, optional: true
  belongs_to :author, class_name: "User", optional: true
  belongs_to :gmail_mailbox, class_name: "Mailbox", optional: true
  has_many :deliveries, class_name: "MailDelivery", dependent: :nullify
  has_many_attached :files

  validates :source, inclusion: { in: SOURCES }
  validates :gmail_only, inclusion: { in: GMAIL_ONLY }, allow_nil: true

  scope :kept, -> { where(discarded_at: nil) }
  # Not those whose email is leaving, or was stopped: it shows as such.
  scope :standing, -> { kept.where.not(id: MailDelivery.pending.where.not(mail_draft_id: nil).select(:mail_draft_id)) }

  scope :recipients_missing, -> { where(gmail_only: "hidden_recipients") }

  scope :recent_first, -> { with_attached_files.includes(:author, :mailbox, mail_conversation: :mailbox).order(updated_at: :desc, id: :desc) }

  def mailbox = mail_conversation&.mailbox || super
  def subject = mail_conversation ? mail_conversation.reply_subject : super
  def recipients_missing? = gmail_only == "hidden_recipients"
  def gmail? = gmail_draft_id.present?
  # Changed here since Gmail's was last the same.
  def ahead? = gmail? && gmail_version != version

  # `email`: { to_people:, cc_people:, bcc_people:, subject:, body_text:, files: }
  def write!(email)
    update!(email.merge(version: version + 1))
    MailDraftJob.set(wait: SETTLED).perform_later(self) if gmail?
  end

  # Gone from the lists at once; Gmail's twin follows, unless one changes one's mind.
  def discard!(wait: GRACE)
    update!(discarded_at: Time.current)
    MailDraftJob.set(wait: wait).perform_later(self)
  end

  def restore! = update!(discarded_at: nil)

  # Its email has left, or a colleague reads it now.
  def finish! = discard!(wait: 0.seconds)

  # What is written for the owner alone stays with them when its conversation is
  # shared: a new email of their own mailbox.
  def stay_in!(own) = update!(mailbox: own, subject: subject, mail_conversation: nil)

  # Gmail's was changed meanwhile: that one comes back as another draft, and
  # nothing written here is lost.
  def part_from_gmail! = update!(gmail_mailbox: nil, gmail_draft_id: nil, gmail_message_id: nil, gmail_version: nil)
end
