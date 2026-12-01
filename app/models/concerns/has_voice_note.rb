# Voice notes (issue #32, Basecamp art. 1056) — a single audio recording captured
# in a composer via the browser MediaRecorder API and uploaded through
# ActiveStorage direct upload. Mixed into every recordable whose composer accepts
# a voice note (Comment, Message, CampfireLine, PingMessage, Document) so the
# attachment and its content-type guard are written ONCE and inherited — same
# spirit as the Recording spine: no parallel architecture per tool.
module HasVoiceNote
  extend ActiveSupport::Concern

  # webm/opus is what MediaRecorder produces in Chromium/Firefox; mp4/aac on Safari.
  # We accept the common audio container types so a forged direct-upload (or the
  # polymorphic API write path) can't smuggle a clearly-non-audio blob into the
  # voice-note slot.
  #
  # IMPORTANT — webm/ogg are *container* formats that hold audio OR video, so
  # ActiveStorage's content-type sniffer (marcel) labels a MediaRecorder
  # `audio/webm` blob as `video/webm` (and `audio/ogg` as `video/ogg`) once the
  # bytes are inspected server-side. A real voice note therefore arrives as one of
  # the `video/*` container types — we must accept those, while still rejecting
  # documents, images and everything else.
  ACCEPTED_AUDIO_TYPES = %w[
    audio/webm audio/ogg audio/mpeg audio/mp4 audio/aac audio/wav audio/x-wav audio/mp3
    video/webm video/ogg application/ogg
  ].freeze

  included do
    has_one_attached :voice_note
    validate :voice_note_must_be_audio
  end

  def voice_note?
    voice_note.attached?
  end

  private

  def voice_note_must_be_audio
    return unless voice_note.attached?

    type = voice_note.content_type.to_s
    return if type.start_with?("audio/") || ACCEPTED_AUDIO_TYPES.include?(type)

    errors.add(:voice_note, I18n.t("errors.voice_note.invalid_type"))
  end
end
