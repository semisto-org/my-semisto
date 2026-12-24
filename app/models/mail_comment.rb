# What a colleague writes under an email, for the team only. « @Camille » calls
# someone, among those who have the Mail lens; « @Nova » asks her something.
class MailComment < ApplicationRecord
  include MentionScan

  BODY_MAX = 5_000

  belongs_to :mail_conversation, optional: true
  # Under a new email that a colleague reads before it leaves (`MailReview`).
  belongs_to :mail_review, optional: true
  belongs_to :creator, class_name: "User", optional: true

  validates :body, presence: true, length: { maximum: BODY_MAX }

  # What it speaks of.
  def place = mail_conversation || mail_review

  # Nova reads conversations only.
  def mentionable_users = @mentionable_users ||= [ *MailSpace.people_of(mention_scan_hub), (User.nova if mail_conversation && MailNova.available?) ].compact

  # Those called by name, then those the conversation concerns: its assignee, those
  # who read an email together there, and whoever has already commented. Each hears of it once.
  def tell!
    called = mentioned_users
    MailNotice.tell(place, kind: "mention", to: called, actor: creator)
    MailNotice.tell(place, kind: "comment", to: followers - called, actor: creator)
    ask_nova if called.any?(&:ai?)
  end

  # Nova's comment holds its place until she has thought.
  def answer!(text)
    update!(body: text, thinking_since: nil)
    tell!
  end

  # She will not answer any more.
  def thinking? = thinking_since.present? && thinking_since > MailNovaDraft::PATIENCE.ago

  # Correcting a comment only tells those it did not call before. False when the
  # new text will not do.
  def rewrite(body)
    before = mentioned_users
    return false unless update(body: body, edited_at: Time.current)

    called = mentioned_users - before
    MailNotice.tell(place, kind: "mention", to: called, actor: creator)
    ask_nova if called.any?(&:ai?)
    true
  end

  private

  # She does not answer herself.
  def ask_nova
    return if creator.nil? || creator.ai?

    answer = mail_conversation.comments.create!(creator: User.nova, body: I18n.t("mail_nova.thinking"), thinking_since: Time.current)
    MailNovaCommentJob.perform_later(answer, self)
  end

  def mention_scan_hub = place.mailbox.hub

  def followers
    review = mail_review || mail_conversation.review
    [ mail_conversation&.assignee, *review&.people, *User.where(id: place.comments.select(:creator_id)) ].compact.uniq
  end
end
