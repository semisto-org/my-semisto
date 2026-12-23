# An email conversation (a Gmail thread) of a shared mailbox: one status and one
# assignee for the whole team. Outside the Recording spine on purpose, see the
# migration `CreateMailSpace`.
class MailConversation < ApplicationRecord
  STATUSES = %w[to_handle waiting done].freeze

  belongs_to :mailbox
  belongs_to :assignee, class_name: "User", optional: true
  has_many :messages, class_name: "MailMessage", dependent: :delete_all

  validates :gmail_thread_id, presence: true
  validates :status, inclusion: { in: STATUSES }

  scope :visible, -> { where(hidden: false) }

  STATUSES.each { |value| define_method(:"#{value}?") { status == value } }
end
