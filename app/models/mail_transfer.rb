# A conversation on its way from one mailbox to another, then the memory of the
# move: an email that still arrives in the mailbox it left finds it again.
class MailTransfer < ApplicationRecord
  # moving     its emails are being placed in the other mailbox
  # done       they stand there, and are in the trash of the mailbox they left
  # failed     Gmail refused: the conversation is back where it was
  # cancelled  taken back before Gmail was asked anything
  STATUSES = %w[moving done failed cancelled].freeze
  # The time to take it back.
  GRACE = 6.seconds

  class Refused < MailConversation::Refused; end

  belongs_to :mail_conversation
  belongs_to :from_mailbox, class_name: "Mailbox"
  belongs_to :to_mailbox, class_name: "Mailbox"
  belongs_to :author, class_name: "User", optional: true

  validates :status, inclusion: { in: STATUSES }

  scope :moving, -> { where(status: "moving") }
  scope :done, -> { where(status: "done") }
  STATUSES.each { |value| define_method(:"#{value}?") { status == value } }

  # For the team the conversation has moved at once; Gmail follows. Nothing goes
  # from the team into someone's own mailbox, unless its owner takes it back.
  def self.start!(conversation, to:, by:, back: false)
    raise Refused, "personal_mailbox" if to.personal? && !back

    transfer = conversation.with_lock do
      raise Refused, "being_moved" if conversation.moving?
      raise Refused, "same_mailbox" if conversation.mailbox_id == to.id
      raise Refused, "mailbox_inactive" unless to.active? && conversation.mailbox.active?
      raise Refused, "being_answered" if conversation.deliveries.on_the_way.exists?
      raise Refused, "in_review" if to.personal? && conversation.review
      raise Refused, "email_scheduled" if conversation.deliveries.exists?(status: "scheduled")

      create!(mail_conversation: conversation, from_mailbox: conversation.mailbox, to_mailbox: to, author: by, from_thread_id: conversation.gmail_thread_id).tap do
        conversation.deliveries.stopped.update_all(mailbox_id: to.id)
        # What she wrote for the owner alone is not for the team.
        conversation.nova_draft&.destroy! if conversation.personal?
        conversation.drafts.each { |draft| draft.stay_in!(conversation.mailbox) } if conversation.personal?
        conversation.update!(mailbox: to, gmail_thread_id: nil)
        conversation.make_private! if to.personal?
      end
    end
    MailTransferJob.set(wait: GRACE).perform_later(transfer)
    transfer
  end

  # « Annuler »: in time, nothing has moved; later, the emails travel back.
  def self.undo!(conversation, by:)
    last = conversation.transfers.order(:id).last
    raise Refused, "not_moved" unless last && last.to_mailbox_id == conversation.mailbox_id
    raise Refused, "personal_mailbox" if last.from_mailbox.personal? && last.from_mailbox.owner_id != by.id
    return if last.moving? && last.cancel!
    raise Refused, "being_moved" if conversation.reload.moving?

    start!(conversation, to: last.from_mailbox, by: by, back: true)
  end

  # Whether it was still time.
  def cancel!
    mail_conversation.with_lock do
      return false unless reload.moving? && started_at.nil?

      update!(status: "cancelled")
      return_home
    end
    true
  end

  # Gmail is about to be asked. False once it was taken back.
  def begin!
    mail_conversation.with_lock do
      return false if reload.cancelled? || failed?

      update!(started_at: Time.current) if started_at.nil?
    end
    true
  end

  # The conversation that these emails of `mailbox` belong to, now that it is
  # elsewhere: they are of the thread it left, or answer one of its emails. What
  # reaches a personal mailbox stays there until its owner shares it.
  def self.followed_from(mailbox, thread_id, references)
    return nil if mailbox.personal?

    away = where(from_mailbox: mailbox).where.not(status: %w[failed cancelled]).order(id: :desc)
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

  # Back in the mailbox it was leaving: what arrived there meanwhile.
  def catch_up!(thread_id = from_thread_id)
    Mailboxes::ThreadSync.new(from_mailbox).call(thread_id) if from_mailbox.active? && !mail_conversation.reload.moving?
  end

  # Gmail would not: the conversation returns where it was, nothing is lost.
  def give_up!
    mail_conversation.with_lock do
      return unless reload.moving?

      update!(status: "failed")
      return_home
    end
    copies.each { |id| to_mailbox.gmail.trash_message(id) } if to_mailbox.active?
    catch_up!
  rescue Mailboxes::ApiError => e
    Rails.error.report(e, handled: true, context: { source: "MailTransfer", transfer: id })
  end

  private

  def return_home
    mail_conversation.deliveries.stopped.update_all(mailbox_id: from_mailbox_id)
    mail_conversation.update!(mailbox: from_mailbox, gmail_thread_id: from_thread_id)
    mail_conversation.make_private! if from_mailbox.personal?
  end
end
