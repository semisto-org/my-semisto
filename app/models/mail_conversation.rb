# An email conversation (a Gmail thread) of a shared mailbox: one status and one
# assignee for the whole team. Outside the Recording spine on purpose, see the
# migration `CreateMailSpace`.
class MailConversation < ApplicationRecord
  STATUSES = %w[to_handle waiting done].freeze

  belongs_to :mailbox
  belongs_to :assignee, class_name: "User", optional: true
  has_many :messages, class_name: "MailMessage", dependent: :delete_all
  has_many :reads, class_name: "MailRead", dependent: :delete_all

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
  end

  def read_by!(user)
    MailRead.upsert({ mail_conversation_id: id, user_id: user.id, read_at: Time.current }, unique_by: %i[mail_conversation_id user_id])
  end

  def unread_by!(user) = reads.where(user: user).delete_all
end
