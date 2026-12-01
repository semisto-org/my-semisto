# Per-question opt-out (ISC-19, design "Stop asking me"). Members are asked an
# automatic check-in by default; an opt-out row removes one person from one
# question's reminders. This is a light annexe — it never mutates the spine.
class CheckinOptout < ApplicationRecord
  belongs_to :question_recording, class_name: "Recording"
  belongs_to :user

  validates :user_id, uniqueness: { scope: :question_recording_id }
end
