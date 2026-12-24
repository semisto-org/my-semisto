# « Où en est-on avec X » (Michael, 2026-12-24, CRM lot 4): Nova reads the card
# and writes a few sentences, on someone's demand. One per contact, shared by
# everyone with the Contacts lens, so she reads ONLY what all of them read: the
# notes of the feed, the requests, the next actions, the organisations. Never the
# emails (Mail lens) nor the Academy registrations (Academy lens).
#
# Nova proposes, people read again: the summary is never written on the card as
# a note, and says when it was written and for whom.
class ContactNovaSummary < ApplicationRecord
  STATUSES = %w[working ready failed].freeze
  PATIENCE = 4.minutes

  belongs_to :contact
  belongs_to :asker, class_name: "User", optional: true

  validates :status, inclusion: { in: STATUSES }

  def self.ask!(contact, by:)
    summary = transaction do
      contact.lock!
      where(contact: contact).delete_all
      create!(contact: contact, asker: by, read_until: ContactNova.last_change(contact))
    end
    ContactNovaSummaryJob.perform_later(summary)
    summary
  end

  def state = status == "working" && created_at < PATIENCE.ago ? "failed" : status

  # Something noted since she read the card.
  def outdated?
    last = ContactNova.last_change(contact)
    !!(last && read_until && last > read_until)
  end
end
