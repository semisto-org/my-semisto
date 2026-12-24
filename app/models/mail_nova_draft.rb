# The answer Nova prepares for a conversation. She never sends: it waits in the
# editor until a person has read it again.
class MailNovaDraft < ApplicationRecord
  STATUSES = %w[working ready failed].freeze
  SOURCES = %w[academy exchanges comments templates knowledge].freeze
  NOTES_MAX = 10_000
  # Past that she will not answer any more.
  PATIENCE = 4.minutes

  belongs_to :mail_conversation
  belongs_to :asker, class_name: "User", optional: true
  belongs_to :last_seen, class_name: "MailMessage", optional: true

  validates :status, inclusion: { in: STATUSES }

  # A new row each time: what an earlier demand still finds is dropped.
  def self.ask!(conversation, by:, notes: nil)
    draft = transaction do
      conversation.lock!
      where(mail_conversation: conversation).delete_all
      create!(mail_conversation: conversation, asker: by, last_seen: conversation.latest_message, notes: notes.to_s.strip.first(NOTES_MAX).presence)
    end
    MailNovaDraftJob.perform_later(draft)
    draft
  end

  # Written while she was answering a comment.
  def self.keep!(conversation, by:, body:, sources:)
    transaction do
      conversation.lock!
      where(mail_conversation: conversation).delete_all
      create!(mail_conversation: conversation, asker: by, last_seen: conversation.latest_message, status: "ready", body: body, sources: sources)
    end
  end

  # An email received since then makes it out of date.
  def current? = last_seen_id == mail_conversation.latest_message&.id

  def state = status == "working" && created_at < PATIENCE.ago ? "failed" : status
end
