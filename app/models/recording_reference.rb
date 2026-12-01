# ISC-46 — an auto-detected link from one recording to another (its body mentions
# the target's URL). Powers the "References" tab ("mentioned in …").
class RecordingReference < ApplicationRecord
  belongs_to :source_recording, class_name: "Recording"
  belongs_to :target_recording, class_name: "Recording"

  validates :target_recording_id, uniqueness: { scope: :source_recording_id }
end
