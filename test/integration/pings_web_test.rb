require "test_helper"

class PingsWebTest < ActionDispatch::IntegrationTest
  setup do
    @one = users(:one)
    @two = users(:two)
    @hub = hubs(:wallonie) # both are members
    sign_in_as @one
    post switch_hub_path(@hub)
  end

  test "start a ping with another member and send a message" do
    assert_difference -> { PingConversation.count }, 1 do
      post pings_path(user_id: @two.id)
    end
    conversation = PingConversation.order(:created_at).last
    assert_equal [ @one.id, @two.id ].sort, conversation.participants.map(&:id).sort

    assert_difference -> { PingMessage.count }, 1 do
      post ping_ping_messages_path(conversation), params: { ping_message: { body: "Salut !" } }
    end
    follow_redirect!
    assert_match "Salut", response.body
    assert_match ApplicationController.helpers.avatar_bg(@one), response.body # message de ping avec avatar (design)
  end

  test "starting a ping with the same person reuses the conversation" do
    post pings_path(user_id: @two.id)
    assert_no_difference -> { PingConversation.count } do
      post pings_path(user_id: @two.id)
    end
  end

  # Bug: after archiving a 1:1, clicking the person again in "Démarrer un ping"
  # reused the archived conversation → show (active-only) raised RecordNotFound →
  # the page "reloaded" instead of opening a ping. Re-pinging must start a fresh
  # conversation (ISC-73: archive irréversible, reprise = nouveau ping).
  test "re-pinging after archiving starts a fresh, viewable conversation (ISC-73)" do
    post pings_path(user_id: @two.id)
    original = PingConversation.order(:created_at).last
    post archive_ping_path(original)
    assert original.reload.archived?, "archive! should set archived_at"

    assert_difference -> { PingConversation.count }, 1 do
      post pings_path(user_id: @two.id)
    end
    fresh = PingConversation.order(:created_at).last
    assert_not_equal original.id, fresh.id, "must not reuse the archived conversation"
    assert_not fresh.archived?, "new conversation must be active"

    # Mène à la nouvelle conversation de la Messagerie (jadis : rebond sur RecordNotFound).
    assert_redirected_to "/app/messagerie/direct/#{fresh.id}"
  end
end
