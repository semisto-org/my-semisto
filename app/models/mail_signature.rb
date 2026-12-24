# What someone signs their emails with (Michael, 2026-12-24): one per person and
# hub, whatever the mailbox, in the light Markdown of the emails. Without it, they
# sign with their first name.
class MailSignature < ApplicationRecord
  BODY_MAX = 2_000

  belongs_to :hub
  belongs_to :user

  normalizes :body, with: ->(value) { value.to_s.gsub(/\r\n?/, "\n").strip }

  validates :body, presence: true, length: { maximum: BODY_MAX }

  # Where one starts from: what we already know of them.
  def self.suggested_to(user, hub)
    [ "**#{user.full_name}**", user.member&.phone.presence, Structure.default_for(hub)&.website.presence ].compact.join("\n")
  end
end
