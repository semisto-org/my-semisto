# What a colleague writes under an email, for the team only. « @Camille » calls
# someone, among those who have the Mail lens.
class MailComment < ApplicationRecord
  include MentionScan

  BODY_MAX = 5_000

  belongs_to :mail_conversation
  belongs_to :creator, class_name: "User", optional: true

  validates :body, presence: true, length: { maximum: BODY_MAX }

  def mentionable_users = @mentionable_users ||= MailSpace.people_of(mail_conversation.mailbox.hub).to_a

  # Those called by name, then those the conversation concerns: its assignee and
  # whoever has already commented. Each hears of it once.
  def tell!
    called = mentioned_users
    MailNotice.tell(mail_conversation, kind: "mention", to: called, actor: creator)
    MailNotice.tell(mail_conversation, kind: "comment", to: followers - called, actor: creator)
  end

  # Correcting a comment only tells those it did not call before. False when the
  # new text will not do.
  def rewrite(body)
    before = mentioned_users
    return false unless update(body: body, edited_at: Time.current)

    MailNotice.tell(mail_conversation, kind: "mention", to: mentioned_users - before, actor: creator)
    true
  end

  private

  def mention_scan_hub = mail_conversation.mailbox.hub

  def followers = [ mail_conversation.assignee, *User.where(id: mail_conversation.comments.select(:creator_id)) ].compact.uniq
end
