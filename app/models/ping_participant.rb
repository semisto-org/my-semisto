class PingParticipant < ApplicationRecord
  belongs_to :ping_conversation
  belongs_to :user

  validates :user_id, uniqueness: { scope: :ping_conversation_id }
end
