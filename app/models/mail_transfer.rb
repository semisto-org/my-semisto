# A conversation on its way from one mailbox to another, then the memory of the
# move: an email that still arrives in the mailbox it left finds it again.
class MailTransfer < ApplicationRecord
  # moving   its emails are being placed in the other mailbox
  # done     they stand there, and are in the trash of the mailbox they left
  # failed   Gmail refused: the conversation is back where it was
  STATUSES = %w[moving done failed].freeze

  class Refused < StandardError; end

  belongs_to :mail_conversation
  belongs_to :from_mailbox, class_name: "Mailbox"
  belongs_to :to_mailbox, class_name: "Mailbox"
  belongs_to :author, class_name: "User", optional: true

  validates :status, inclusion: { in: STATUSES }

  scope :moving, -> { where(status: "moving") }
  STATUSES.each { |value| define_method(:"#{value}?") { status == value } }

  # For the team the conversation has moved at once; Gmail follows.
  def self.start!(conversation, to:, by:)
    transfer = conversation.with_lock do
      raise Refused, "being_moved" if conversation.moving?
      raise Refused, "same_mailbox" if conversation.mailbox_id == to.id
      raise Refused, "mailbox_inactive" unless to.active? && conversation.mailbox.active?
      raise Refused, "being_answered" if conversation.deliveries.on_the_way.exists?

      create!(mail_conversation: conversation, from_mailbox: conversation.mailbox, to_mailbox: to, author: by, from_thread_id: conversation.gmail_thread_id).tap do
        conversation.deliveries.stopped.update_all(mailbox_id: to.id)
        conversation.update!(mailbox: to, gmail_thread_id: nil)
      end
    end
    MailTransferJob.perform_later(transfer)
    transfer
  end

  # The conversation that these emails of `mailbox` belong to, now that it is
  # elsewhere: they are of the thread it left, or answer one of its emails.
  def self.followed_from(mailbox, thread_id, references)
    away = where(from_mailbox: mailbox).where.not(status: "failed").order(id: :desc)
    found = away.find_by(from_thread_id: thread_id)
    if found.nil? && references.any?
      found = away.joins(mail_conversation: :messages).find_by(mail_messages: { message_id_header: references })
    end
    found unless found.nil? || found.mail_conversation.mailbox_id == mailbox.id || !found.mail_conversation.mailbox.active?
  end

  # An email of the thread now stands at `id` in the other mailbox.
  def carry!(source_id, id, thread_id:, copy:)
    update!(carried: carried.merge(source_id => id), copies: copy ? copies + [ id ] : copies, to_thread_id: to_thread_id || thread_id)
  end

  # Gmail would not: the conversation returns where it was, nothing is lost.
  def give_up!
    conversation = mail_conversation
    conversation.with_lock do
      return unless reload.moving?

      conversation.deliveries.stopped.update_all(mailbox_id: from_mailbox_id)
      conversation.update!(mailbox: from_mailbox, gmail_thread_id: from_thread_id)
      update!(status: "failed")
    end
    copies.each { |id| to_mailbox.gmail.trash_message(id) } if to_mailbox.active?
  rescue Mailboxes::ApiError => e
    Rails.error.report(e, handled: true, context: { source: "MailTransfer", transfer: id })
  end
end
