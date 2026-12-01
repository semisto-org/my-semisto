# "Shhh" (ISC-44) — the muter stops receiving notifications triggered by the muted
# person's activity. Directed actions still fire; the notify pipeline filters here.
class Mute < ApplicationRecord
  belongs_to :muter, class_name: "User"
  belongs_to :muted, class_name: "User"

  validates :muted_id, uniqueness: { scope: :muter_id }
end
