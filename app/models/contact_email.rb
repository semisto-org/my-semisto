# Another address of a contact, beside `contacts.email`, which stays the one we
# write to. It finds the same card again, and opens nothing: the addresses one
# signs in with are the member's (`MemberEmail`).
class ContactEmail < ApplicationRecord
  belongs_to :contact

  normalizes :email, with: ->(value) { value.to_s.strip.downcase }
  validates :email, presence: true, uniqueness: { scope: :contact_id }, format: { with: URI::MailTo::EMAIL_REGEXP, allow_blank: true }
  validate :free_in_hub, if: -> { contact && email.present? }

  private

  def free_in_hub
    errors.add(:email, :taken_in_hub) if contact.email_twin_in_hub(email)
  end
end
