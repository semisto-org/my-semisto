# Who has a conversation open right now, and who is writing in it. The screen
# says so every few seconds; a silent one is gone.
class MailPresence < ApplicationRecord
  ALIVE = 25.seconds

  belongs_to :mail_conversation
  belongs_to :user

  scope :alive, -> { where(seen_at: ALIVE.ago..) }
end
