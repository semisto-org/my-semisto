# An email conversation (a Gmail thread) of a mailbox: one status and one assignee
# for the whole team, or a status for oneself in a personal mailbox. Outside the Recording spine on purpose, see the
# migration `CreateMailSpace`.
class MailConversation < ApplicationRecord
  include MailBin

  STATUSES = %w[to_handle waiting done].freeze

  # What cannot be done with it now; the message is the code the screen explains.
  class Refused < StandardError; end

  belongs_to :mailbox
  belongs_to :assignee, class_name: "User", optional: true
  # An issue of a letter: no status nor assignee shows as long as it is filed there.
  belongs_to :newsletter, class_name: "MailNewsletter", foreign_key: :mail_newsletter_id, optional: true, inverse_of: :conversations
  belongs_to :issue_of, class_name: "MailConversation", optional: true
  has_many :twins, class_name: "MailConversation", foreign_key: :issue_of_id, dependent: :nullify, inverse_of: :issue_of
  has_many :messages, class_name: "MailMessage", dependent: :delete_all
  has_many :reads, class_name: "MailRead", dependent: :delete_all
  has_many :presences, class_name: "MailPresence", dependent: :delete_all
  has_many :deliveries, class_name: "MailDelivery", dependent: :destroy
  has_one :scheduled_delivery, -> { waiting_for_their_hour }, class_name: "MailDelivery", dependent: nil, inverse_of: false
  has_many :drafts, class_name: "MailDraft", dependent: :destroy
  has_one :review, class_name: "MailReview", dependent: :destroy
  has_many :comments, class_name: "MailComment", dependent: :delete_all
  has_many :notifications, dependent: :delete_all
  has_one :nova_draft, class_name: "MailNovaDraft", dependent: :delete
  has_many :tasks, class_name: "MailTask", dependent: :delete_all
  has_many :bookmarks, as: :bookmarkable, dependent: :delete_all
  has_many :transfers, class_name: "MailTransfer", dependent: :delete_all

  validates :status, inclusion: { in: STATUSES }

  delegate :personal?, to: :mailbox

  scope :visible, -> { where(hidden: false) }
  scope :at_work, -> { where(mail_newsletter_id: nil) }
  # Received in two mailboxes, an issue counts once.
  scope :issues, -> { where.not(mail_newsletter_id: nil).where(issue_of_id: nil) }
  scope :due, ->(today) { visible.at_work.where(status: "waiting", waiting_until: ..today) }

  STATUSES.each { |value| define_method(:"#{value}?") { status == value } }

  # Its emails are travelling to another mailbox: nobody answers meanwhile.
  def moving? = gmail_thread_id.nil?

  # Gmail's inbox holds what waits for the team, and nothing else.
  def misplaced? = in_inbox != belongs_in_inbox?
  def belongs_in_inbox? = !done? && mail_newsletter_id.nil?

  # Someone decides. « Traité » also archives the thread in Gmail, and taking a
  # conversation back out of « Traité » returns it to the inbox there.
  def change_status!(value, waiting_until: nil)
    update!(status: value, waiting_until: value == "waiting" ? waiting_until : nil)
    MailInboxJob.perform_later(self) if mailbox.active? && !moving? && misplaced?
  end

  # The day chosen for a waiting conversation has come: back to « À traiter »,
  # unread for everyone.
  def resurface!
    transaction do
      reads.delete_all
      change_status!("to_handle")
    end
    MailNotice.tell(self, kind: "mail_reminder", to: personal? ? mailbox.owner : assignee)
  end

  # Given to someone, or to nobody.
  def assign!(user, by:, quiet: false)
    former = assignee
    return if former == user

    update!(assignee: user)
    MailNotice.withdraw!(self, former) if former
    MailNotice.tell(self, kind: "assignment", to: user, actor: by) unless quiet
  end

  # In a personal mailbox nobody is in charge, and no letter is filed.
  def make_private!
    update!(assignee: nil, newsletter: nil, issue_of: nil)
    twins.update_all(issue_of_id: nil)
    review&.destroy!
    notifications.where.not(recipient: mailbox.owner).delete_all
    bookmarks.where.not(user: mailbox.owner).delete_all
  end

  def read_by!(user)
    MailRead.upsert({ mail_conversation_id: id, user_id: user.id, read_at: Time.current }, unique_by: %i[mail_conversation_id user_id])
  end

  def unread_by!(user) = reads.where(user: user).delete_all

  def latest_message = messages.visible.order(:sent_at, :id).last

  # « Je suis là » : who else is reading or writing.
  def seen_by!(user, writing:)
    MailPresence.upsert({ mail_conversation_id: id, user_id: user.id, writing: writing, seen_at: Time.current }, unique_by: %i[mail_conversation_id user_id])
  end

  # Two conversations about the same emails become one: this one, with what was
  # said in the other.
  def absorb!(other)
    [ other.comments, other.deliveries, other.transfers, other.drafts ].each { |rows| rows.update_all(mail_conversation_id: id) }
    self.assignee ||= other.assignee
    other.review&.update!(mail_conversation: self) if review.nil?
    other.bookmarks.where.not(user_id: bookmarks.select(:user_id)).update_all(bookmarkable_id: id)
    other.messages.delete_all
    other.reload.destroy!
  end

  def reply_subject = subject.to_s.match?(/\A\s*(re|tr|aw|sv)\s*:/i) ? subject : "Re: #{subject}".strip

  # Everyone the last received email was for, as « Répondre à tous » does. Our own
  # addresses stay out; a form of our website writes from it, and names the person
  # in « Reply-To ».
  def reply_to
    received = messages.visible.where(outgoing: false).order(:sent_at, :id).last
    last = received || latest_message
    return { to: [], cc: [] } if last.nil?
    return { to: last.to_people, cc: last.cc_people } if received.nil?

    email = received.reply_to_email || received.from_email
    person = { "name" => email == received.from_email ? received.from_name : (correspondent_name if email == correspondent_email), "email" => email }
    others = (received.to_people + received.cc_people).reject { |p| p["email"].in?([ *mailbox.sister_addresses, person["email"] ]) }
    { to: [ person ].select { |p| p["email"].present? }, cc: others.uniq { |p| p["email"] } }
  end
end
