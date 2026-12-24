# An email a colleague reads before it leaves (« Faire relire », Michael,
# 2026-12-24). One person at a time holds the pen, so that two people never write
# over each other: the reviewer while it is asked, its author otherwise. It is
# gone once the email has left (`finish!`).
class MailReview < ApplicationRecord
  # asked       the reviewer reads it, corrects it, says yes or sends it
  # approved    read: its author sends it
  # taken_back  its author writes again
  STATUSES = %w[asked approved taken_back].freeze
  NOTE_MAX = 1_000

  belongs_to :mail_conversation, optional: true
  # Of a new email; an answer follows its conversation.
  belongs_to :mailbox, optional: true
  belongs_to :author, class_name: "User", optional: true
  belongs_to :reviewer, class_name: "User", optional: true
  has_many :deliveries, class_name: "MailDelivery", dependent: :nullify
  has_many :comments, class_name: "MailComment", dependent: :delete_all
  has_many :notifications, dependent: :delete_all
  has_many_attached :files

  validates :status, inclusion: { in: STATUSES }
  validates :body_text, presence: true

  # Not those whose email is leaving, or was stopped: it shows as such.
  scope :standing, -> { where.not(id: MailDelivery.pending.where.not(mail_review_id: nil).select(:mail_review_id)) }
  scope :of, ->(user) { where(author: user).or(where(reviewer: user)) }
  # Whose turn it is to do something.
  scope :awaiting, ->(user) { where(status: "asked", reviewer: user).or(where(status: "approved", author: user)) }

  STATUSES.each { |value| define_method(:"#{value}?") { status == value } }

  def mailbox = mail_conversation&.mailbox || super
  def holder = asked? ? reviewer : author
  def held_by?(user) = user.present? && holder == user
  def people = [ author, reviewer ].compact
  def subject = mail_conversation ? mail_conversation.reply_subject : super

  # `email`: { to_people:, cc_people:, bcc_people:, subject:, body_text:, files: }
  def ask!(reviewer:, note:, email:)
    update!(email.merge(reviewer: reviewer, note: note.presence, status: "asked", turn: persisted? ? turn + 1 : 1, before: nil))
    update!(before: snapshot)
    tell("mail_review", to: reviewer, actor: author)
  end

  # « C'est bon », with the corrections.
  def approve!(email)
    pass!("approved", email)
    tell("mail_reviewed", to: author, actor: reviewer)
  end

  def take_back! = pass!("taken_back", { before: nil })

  # It has left; `conversation` holds it from now on, with what was said about it.
  def finish!(conversation, sender:)
    if conversation
      comments.update_all(mail_conversation_id: conversation.id, mail_review_id: nil)
      MailNotice.tell(conversation, kind: "mail_review_sent", to: author, actor: sender) unless sender == author
    end
    withdraw!
    reload.destroy!
  end

  # What it was when the review was asked, nil when nothing changed since.
  def corrected_from
    return nil if before.blank?

    # Those asked before hidden recipients were kept say nothing of them.
    was = { "bcc" => [] }.merge(before)
    was unless was == snapshot
  end

  # Nobody waits for the reviewer any more.
  def withdraw! = MailNotice.withdraw!(place, reviewer, kinds: %w[mail_review])

  private

  def pass!(status, changes)
    update!(changes.merge(status: status, turn: turn + 1))
    withdraw!
  end

  def place = mail_conversation || self
  def tell(kind, to:, actor:) = MailNotice.tell(place, kind: kind, to: to, actor: actor)

  def snapshot
    { "to" => to_people, "cc" => cc_people, "bcc" => bcc_people, "subject" => subject, "body" => body_text, "files" => files.map { |f| f.filename.to_s } }
  end
end
