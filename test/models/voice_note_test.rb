require "test_helper"

# Voice notes (#32) live on the recordable via the shared HasVoiceNote concern —
# one audio blob per Comment / Message / CampfireLine / PingMessage / Document,
# validated as audio. These tests prove the spine: an audio blob attaches and
# persists, and a non-audio blob is rejected, on EACH composer's recordable.
class VoiceNoteTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @author = users(:one)
    @other = users(:two)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @author)
    @project.project_memberships.create!(user: @author)
  end

  # --- helpers -------------------------------------------------------------

  # A MediaRecorder webm/opus blob: the EBML/Matroska magic bytes (\x1aE\xdf\xa3)
  # are what a real browser recording starts with. ActiveStorage sniffs these to
  # `video/webm` server-side (webm is a container, see HasVoiceNote) — exactly the
  # production case we must accept.
  def audio_io
    { io: StringIO.new("\x1aE\xdf\xa3fake-opus-voice-note"), filename: "note.webm", content_type: "audio/webm" }
  end

  def assert_audio_persists(record, attachment: :voice_note)
    record.public_send(attachment).attach(**audio_io)
    assert record.save, "expected #{record.class} to save with an audio voice note: #{record.errors.full_messages}"
    record.reload
    att = record.public_send(attachment)
    assert att.attached?, "#{record.class} voice note should be attached after reload"
    assert_includes HasVoiceNote::ACCEPTED_AUDIO_TYPES, att.content_type,
                    "#{record.class} voice note content type #{att.content_type.inspect} should be an accepted audio container"
    assert_equal "note.webm", att.filename.to_s
  end

  def assert_non_audio_rejected(record, attachment: :voice_note)
    record.public_send(attachment).attach(io: StringIO.new("not audio"), filename: "doc.pdf", content_type: "application/pdf")
    assert_not record.valid?, "#{record.class} must reject a non-audio voice note"
    assert record.errors.of_kind?(attachment, :invalid) ||
           record.errors[attachment].any?,
           "#{record.class} should add an error on :voice_note for a non-audio blob"
  end

  # --- Comment -------------------------------------------------------------

  test "a comment accepts and persists an audio voice note" do
    message = Recording.compose!(bucket: @project, creator: @author, recordable: Message.new, title: "M")
    comment = message.comment!(creator: @author, body: "<div>texte</div>")
    assert_audio_persists comment.recordable
  end

  test "a comment rejects a non-audio voice note" do
    comment = Comment.new
    assert_non_audio_rejected comment
  end

  # --- Message -------------------------------------------------------------

  test "a message accepts and persists an audio voice note" do
    message = Recording.compose!(bucket: @project, creator: @author, recordable: Message.new, title: "M")
    assert_audio_persists message.recordable
  end

  test "a message rejects a non-audio voice note" do
    assert_non_audio_rejected Message.new
  end

  # --- Document (ISC-594 — « everywhere you can type ») --------------------

  test "a document accepts and persists an audio voice note" do
    document = Recording.compose!(bucket: @project, creator: @author, recordable: Document.new, title: "D")
    assert_audio_persists document.recordable
  end

  test "a document rejects a non-audio voice note" do
    assert_non_audio_rejected Document.new
  end

  # --- CampfireLine --------------------------------------------------------

  test "a campfire line accepts a voice note with no text body" do
    campfire = @project.install_tool!(kind: "campfire", name: "Chat", creator: @author).root_recording.recordable
    line = campfire.lines.new(creator: @author) # no body — voice note only
    assert_audio_persists line
  end

  test "a campfire line rejects a non-audio voice note" do
    campfire = @project.install_tool!(kind: "campfire", name: "Chat", creator: @author).root_recording.recordable
    line = campfire.lines.new(creator: @author, body: "coucou")
    assert_non_audio_rejected line
  end

  # --- PingMessage ---------------------------------------------------------

  test "a ping message accepts a voice note with no text body" do
    conversation = PingConversation.create!(hub: @hub)
    conversation.ping_participants.create!(user: @author)
    conversation.ping_participants.create!(user: @other)
    message = conversation.ping_messages.new(creator: @author) # voice note only
    assert_audio_persists message
  end

  test "a ping message rejects a non-audio voice note" do
    conversation = PingConversation.create!(hub: @hub)
    conversation.ping_participants.create!(user: @author)
    message = conversation.ping_messages.new(creator: @author, body: "hello")
    assert_non_audio_rejected message
  end
end
