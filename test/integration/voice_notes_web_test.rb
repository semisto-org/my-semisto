require "test_helper"

# #110 (Basecamp art. 1056) — the voice-note UI wiring. The MediaRecorder capture
# itself is client-side (Playwright, not run here), but the server contract is
# covered end-to-end: each composer's create path permits and attaches the
# voice_note blob, a voice-note-only post stays valid where the backend allows it,
# and the attached note renders an <audio> player in the thread.
class VoiceNotesWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @two  = users(:two)
    @hub  = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  def audio_upload
    fixture_file_upload("voice-note.webm", "audio/webm")
  end

  # --- Comment (message thread) ----------------------------------------------

  test "a comment attaches a voice note and renders a player" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                 recordable: Message.new, title: "Sujet")

    post message_comments_path(message), params: { comment: { body: "Écoute ça", voice_note: audio_upload } }
    follow_redirect!
    assert_response :success

    comment = message.comments.last
    assert comment.recordable.voice_note.attached?, "the comment should carry a voice note"
    assert_select "[data-testid=voice-note-player]"
  end

  test "the voice note player loads its metadata so the length shows before play" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                 recordable: Message.new, title: "Sujet")

    post message_comments_path(message), params: { comment: { body: "Écoute ça", voice_note: audio_upload } }
    follow_redirect!

    assert_select "audio[data-testid=voice-note-player][preload=metadata][data-controller~=audio-duration]"
    assert_select "audio[data-testid=voice-note-player][preload=none]", count: 0
  end

  # --- Campfire (voice-note-only allowed) ------------------------------------

  test "a voice-note-only campfire line is valid and posts" do
    chat = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    assert_difference -> { CampfireLine.count }, 1 do
      post campfire_campfire_lines_path(chat), params: { campfire_line: { body: "", voice_note: audio_upload } }
    end
    line = chat.recordable.lines.last
    assert line.voice_note.attached?
    assert line.body.blank?, "voice-note-only line keeps a blank body"
  end

  # --- Ping (voice-note-only allowed) ----------------------------------------

  test "a ping message attaches a voice note" do
    post pings_path(user_id: @two.id)
    conversation = PingConversation.order(:created_at).last

    assert_difference -> { PingMessage.count }, 1 do
      post ping_ping_messages_path(conversation), params: { ping_message: { body: "", voice_note: audio_upload } }
    end
    message = conversation.ping_messages.last
    assert message.voice_note.attached?

    get messagerie_ping_path(conversation)
    assert_select "[data-testid=voice-note-player]"
  end

  # --- Composers expose the mic button ---------------------------------------

  test "the campfire composer exposes the mic button" do
    chat = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    get messagerie_salon_path(chat)
    assert_select "[data-testid=voice-record-button]"
  end
end
