class CardAssignment < ApplicationRecord
  include Assigning

  belongs_to :card
  belongs_to :user

  validates :user_id, uniqueness: { scope: :card_id }

  private

  def assignment_recording = card.recording
end
