# « Ça m'intéresse »: a colleague who would like to take part in a request
# without carrying it (Design Morning, 2026-12-08: « cocher son intérêt »).
class ContactRequestInterest < ApplicationRecord
  belongs_to :contact_request
  belongs_to :user

  validates :user_id, uniqueness: { scope: :contact_request_id }
end
