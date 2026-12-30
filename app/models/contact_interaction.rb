# What was said with someone, and how: a call, a meeting, an email written
# outside the Mail lens, a visit or a plain note (Michael, 2026-12-24, CRM lot 1).
# It is dated by when it happened, not when it was typed: a call noted the next
# morning sits in yesterday's place in the relationship feed.
class ContactInteraction < ApplicationRecord
  KINDS = %w[call meeting email visit linkedin note].freeze

  belongs_to :contact
  belongs_to :author, class_name: "User", optional: true
  belongs_to :contact_request, optional: true
  # Attached from a meeting where the contact was cited (`MeetingContacts`).
  belongs_to :schedule_entry, optional: true
  has_rich_text :body

  validates :kind, inclusion: { in: KINDS }
  validates :occurred_at, presence: true
  validate :body_present

  after_save_commit -> { contact_request&.first_contact!(occurred_at) unless kind == "note" }, if: :contact_request_id?

  scope :chronological, -> { order(occurred_at: :desc, id: :desc) }

  # Those called by « @name » among the people who may read the card. The author
  # never calls themself.
  def mentioned_users
    recording = contact.recording
    return [] unless recording && body.to_plain_text.include?("@")

    MentionParser.new(hub: contact.hub, text: body.to_plain_text, audience: recording.mentionable_users).users - [ author ].compact
  end

  # Told once, on the contact's card: the notification opens the card.
  def tell!(already: [])
    called = mentioned_users - already
    contact.recording&.notify!(kind: "mention", actor: author, recipients: called) if called.any?
    called
  end

  private

  def body_present
    errors.add(:body, :blank) if body.blank? || body.to_plain_text.strip.empty?
  end
end
