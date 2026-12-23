# An email conversation (a Gmail thread) of a shared mailbox: one status and one
# assignee for the whole team. Outside the Recording spine on purpose, see the
# migration `CreateMailSpace`.
class MailConversation < ApplicationRecord
  STATUSES = %w[to_handle waiting done].freeze

  belongs_to :mailbox
  belongs_to :assignee, class_name: "User", optional: true
  has_many :messages, class_name: "MailMessage", dependent: :delete_all
  has_many :reads, class_name: "MailRead", dependent: :delete_all
  has_many :presences, class_name: "MailPresence", dependent: :delete_all
  has_many :deliveries, class_name: "MailDelivery", dependent: :destroy
  has_many :comments, class_name: "MailComment", dependent: :delete_all
  has_many :notifications, dependent: :delete_all

  validates :gmail_thread_id, presence: true
  validates :status, inclusion: { in: STATUSES }

  scope :visible, -> { where(hidden: false) }
  scope :due, ->(today) { where(status: "waiting", waiting_until: ..today) }

  STATUSES.each { |value| define_method(:"#{value}?") { status == value } }

  # Someone decides. « Traité » also archives the thread in Gmail, and taking a
  # conversation back out of « Traité » returns it to the inbox there.
  def change_status!(value, waiting_until: nil)
    update!(status: value, waiting_until: value == "waiting" ? waiting_until : nil)
    MailInboxJob.perform_later(self) if mailbox.active? && in_inbox == done?
  end

  # The day chosen for a waiting conversation has come: back to « À traiter »,
  # unread for everyone.
  def resurface!
    transaction do
      reads.delete_all
      change_status!("to_handle")
    end
    MailNotice.tell(self, kind: "mail_reminder", to: assignee)
  end

  # Given to someone, or to nobody.
  def assign!(user, by:)
    former = assignee
    return if former == user

    update!(assignee: user)
    MailNotice.withdraw!(self, former) if former
    MailNotice.tell(self, kind: "assignment", to: user, actor: by)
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

  def reply_subject = subject.to_s.match?(/\A\s*(re|tr|aw|sv)\s*:/i) ? subject : "Re: #{subject}".strip

  # Everyone the last received email was for, as « Répondre à tous » does. Our own
  # address stays out; a form of our website writes from it, and names the person
  # in « Reply-To ».
  def reply_to
    received = messages.visible.where(outgoing: false).order(:sent_at, :id).last
    last = received || latest_message
    return { to: [], cc: [] } if last.nil?
    return { to: last.to_people, cc: last.cc_people } if received.nil?

    email = received.reply_to_email || received.from_email
    person = { "name" => email == received.from_email ? received.from_name : (correspondent_name if email == correspondent_email), "email" => email }
    others = (received.to_people + received.cc_people).reject { |p| p["email"].in?([ mailbox.email_address, person["email"] ]) }
    { to: [ person ].select { |p| p["email"].present? }, cc: others.uniq { |p| p["email"] } }
  end
end
