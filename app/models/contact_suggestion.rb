# Something to complete on a contact (Michael, 2026-12-30), found by
# `ContactCompletion`, decided by a person.
#
#   organisation  a person without their organisation: `organisation` when its card
#                 exists, else details {name}, blank when only the domain is known
#   phone         details {phone}
#   email         another address of theirs, seen under the same name: details {email}
#   place         details {postal_code, city, country}
#   name          a card named by its address: details {first_name, last_name}
#   new_contact   somebody the team writes with and who has no card:
#                 details {email, first_name, last_name, organisation, phone, city}
#
# With a `mailbox`, it was read in somebody's own mailbox: its owner alone sees it.
class ContactSuggestion < ApplicationRecord
  KINDS = %w[organisation name phone email place new_contact].freeze
  # What comes from `mail` is only shown to those who have the Mail space.
  SOURCES = %w[domain registration mail].freeze
  STATUSES = %w[pending accepted dismissed].freeze

  belongs_to :hub
  scope_regime :hub
  belongs_to :contact, optional: true
  belongs_to :organisation, class_name: "Contact", optional: true
  belongs_to :mailbox, optional: true
  belongs_to :decided_by, class_name: "User", optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :source, inclusion: { in: SOURCES }
  validates :status, inclusion: { in: STATUSES }
  validates :key, presence: true, uniqueness: { scope: %i[hub_id mailbox_id] }

  scope :pending, -> { where(status: "pending") }
  scope :shared, -> { where(mailbox_id: nil) }
  scope :readable, ->(mail:) { mail ? all : where.not(source: "mail") }

  def dismiss!(by:) = update!(status: "dismissed", decided_by: by, decided_at: Time.current)
end
