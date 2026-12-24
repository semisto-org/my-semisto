# A letter filed under « Newsletters »: its issues leave the mailboxes and the
# work of the team, those already received and the next ones. A conversation is an
# issue as long as nothing else is said in it: someone of the same organisation
# who writes in person still arrives in the mailbox.
class MailNewsletter < ApplicationRecord
  class Refused < StandardError; end

  # The same issue sent to two of our mailboxes leaves at about the same time.
  SAME_ISSUE = 2.days
  # Older than this, an issue nobody opened is no longer news.
  NEWS = 30.days

  belongs_to :hub
  scope_regime :hub
  belongs_to :author, class_name: "User", optional: true
  belongs_to :unsubscribed_by, class_name: "User", optional: true
  has_many :conversations, class_name: "MailConversation", dependent: :nullify

  validates :name, presence: true
  validate { errors.add(:base, :invalid) unless list_id.present? ^ sender_email.present? }

  # What recognises the letter this email belongs to. Some senders give each issue
  # a list of its own: the sender then says more than the list.
  def self.key_of(message, hub)
    return { sender_email: message.from_email } if message.list_id.nil?

    of_hub = MailMessage.where(mailbox_id: hub.mailboxes.select(:id), outgoing: false)
    alone = of_hub.where(list_id: message.list_id).distinct.count(:mail_conversation_id) <= 1
    if alone && of_hub.where(from_email: message.from_email).where.not(list_id: message.list_id).exists?
      { sender_email: message.from_email, lists_only: true }
    else
      { list_id: message.list_id }
    end
  end

  # The letter this conversation would become. Refused: there is nothing to file.
  def self.of(conversation)
    raise Refused, "personal_mailbox" if conversation.personal?

    message = conversation.messages.visible.where(outgoing: false).order(:sent_at, :id).last
    raise Refused, "not_received" if message.nil? || message.from_email.blank?
    raise Refused, "ours" if message.from_email.in?(conversation.mailbox.sister_addresses)

    key = key_of(message, conversation.mailbox.hub)
    find_or_initialize_by(hub: conversation.mailbox.hub, **key.except(:lists_only)) do |n|
      n.assign_attributes(key.merge(name: (message.from_name.presence || message.from_email).truncate(120)))
    end
  end

  # Files a conversation, and with it the issues already received.
  def self.file!(conversation, by:)
    newsletter = of(conversation)
    newsletter.author ||= by
    transaction do
      newsletter.save!
      newsletter.take!([ conversation.id, *newsletter.received_ids ])
    end
    newsletter.settle_gmail
    newsletter
  rescue ActiveRecord::RecordNotUnique
    retry
  end

  # The letter an email just received belongs to.
  def self.recognise(hub_id, list_id:, sender:)
    where(hub_id: hub_id).where("list_id = :list OR sender_email = :sender", list: list_id, sender: sender)
                         .order(Arel.sql("list_id NULLS LAST")).find { |n| n.takes?(list_id: list_id, sender: sender) }
  end

  def takes?(list_id:, sender:)
    return self.list_id == list_id if self.list_id

    sender_email == sender && (!lists_only || list_id.present?)
  end

  # The conversations of the mailboxes that hold this letter, and nothing else.
  def received_ids
    letters = MailMessage.visible.where(mailbox_id: hub.mailboxes.select(:id), outgoing: false)
    letters = list_id ? letters.where(list_id: list_id) : letters.where(from_email: sender_email)
    letters = letters.where.not(list_id: nil) if lists_only
    ids = letters.distinct.pluck(:mail_conversation_id)
    talked = MailMessage.visible.where(mail_conversation_id: ids).where.not(id: letters.select(:id)).distinct.pluck(:mail_conversation_id)
    MailConversation.visible.where(id: ids - talked, mail_newsletter_id: [ nil, id ]).pluck(:id)
  end

  def take!(ids)
    conversations_taken = MailConversation.where(id: ids)
    Notification.unread.where(mail_conversation_id: ids, kind: %w[assignment mail_message mail_reminder]).delete_all
    conversations_taken.update_all(mail_newsletter_id: id, updated_at: Time.current)
    pair!
  end

  # An issue received in two mailboxes is shown once, with all that was said of it.
  # `subject`: only the issues of that name.
  def pair!(subject: :any)
    issues = conversations.visible.where.not(last_message_at: nil)
    issues = issues.where(subject: subject) unless subject == :any
    commented = MailComment.where(mail_conversation_id: issues.select(:id)).distinct.pluck(:mail_conversation_id).to_set
    issues.sort_by { |c| [ commented.include?(c.id) ? 0 : 1, c.id ] }.group_by(&:subject).each_value do |same|
      shown = []
      same.each do |issue|
        first = shown.find { |s| s.mailbox_id != issue.mailbox_id && (s.last_message_at - issue.last_message_at).abs < SAME_ISSUE }
        shown << issue if first.nil?
        issue.comments.update_all(mail_conversation_id: first.id) if first && commented.include?(issue.id)
        issue.update!(issue_of: first) if issue.issue_of_id != first&.id
      end
    end
  end

  # « Ce n'est pas une newsletter »: each issue finds again its mailbox, the
  # person in charge and the status it had.
  def undo!
    mailboxes = self.mailboxes.to_a
    transaction do
      conversations.update_all(mail_newsletter_id: nil, issue_of_id: nil, updated_at: Time.current)
      destroy!
    end
    mailboxes.each { |mailbox| MailFilingJob.perform_later(mailbox) }
  end

  def mailboxes = Mailbox.where(id: conversations.visible.select(:mailbox_id)).ordered
  def settle_gmail = mailboxes.each { |mailbox| MailFilingJob.perform_later(mailbox) }

  def unsubscription = Mailboxes::Unsubscription.new(self)
end
