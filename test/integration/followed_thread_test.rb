require "test_helper"

# « Ne plus suivre ce fil » (Michael, 2026-10-28, « comme sur Slack ») : les
# réponses ne notifient plus qui a cessé de suivre, une @mention passe quand
# même, répondre dans le fil le fait suivre de nouveau. Côté API :
# POST/DELETE /thread_unfollows (le bouton du panneau de la Messagerie React).
class FollowedThreadTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @me)
    @project.project_memberships.create!(user: @me)
    @project.project_memberships.create!(user: @other_one)
    @channel = @project.install_tool!(kind: "campfire", name: "Chat", creator: @me).root_recording
    @rows = @channel.recordable.lines
    @root = @rows.create!(creator: @other_one, body: "On plante quand les poiriers ?")
    @rows.create!(creator: @me, body: "Jeudi ?", thread_parent: @root)
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  test "ne plus suivre : les réponses ne me notifient plus, et suivre de nouveau les rétablit" do
    ThreadUnfollow.unfollow!(@me, @root)
    assert ThreadUnfollow.unfollowed?(@me, @root)

    Notification.delete_all
    @rows.create!(creator: @other_one, body: "Oui, 9 h", thread_parent: @root, also_in_channel: false)
    assert_not Notification.where(recording: @channel, recipient: @me).exists?, "un fil qu'on ne suit plus ne notifie plus"
    assert_not_includes @root.thread_participants, @me

    ThreadUnfollow.follow!(@me, @root)
    assert_not ThreadUnfollow.unfollowed?(@me, @root)
    Notification.delete_all
    @rows.create!(creator: @other_one, body: "Ou vendredi", thread_parent: @root, also_in_channel: false)
    assert Notification.where(recording: @channel, recipient: @me).exists?, "suivi de nouveau, le fil notifie"
  end

  test "une @mention passe quand même" do
    ThreadUnfollow.unfollow!(@me, @root)
    Notification.delete_all
    @rows.create!(creator: @other_one, body: "@#{@me.handle} tu confirmes ?", thread_parent: @root, also_in_channel: false)
    assert Notification.where(recipient: @me).exists?, "la mention nominative notifie"
  end

  test "répondre dans le fil le fait suivre de nouveau" do
    ThreadUnfollow.unfollow!(@me, @root)
    headers = { "Authorization" => "Bearer #{ApiToken.create!(user: @me, hub: @hub, name: "fils", scopes: %w[projecto]).raw_token}" }
    post "/api/v1/recordings/#{@channel.id}/lines", params: { body: "Finalement jeudi", thread_parent_id: @root.id }, headers: headers, as: :json
    assert_response :created
    assert_not ThreadUnfollow.unfollowed?(@me, @root)
  end

  test "dans un message direct aussi" do
    ping = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    root = ping.ping_messages.create!(creator: @other_one, body: "Le devis ?")
    ping.ping_messages.create!(creator: @me, body: "Demain", thread_parent: root)
    ThreadUnfollow.unfollow!(@me, root)
    assert ThreadUnfollow.unfollowed?(@me, root)
    answer = ping.ping_messages.create!(creator: @other_one, body: "Merci", thread_parent: root, also_in_channel: false)
    assert_not_includes answer.notification_recipients, @me
  end

  test "API : ne plus suivre puis suivre de nouveau" do
    headers = { "Authorization" => "Bearer #{ApiToken.create!(user: @me, hub: @hub, name: "fils", scopes: %w[projecto]).raw_token}" }
    answer = @root.thread_replies.first
    post "/api/v1/thread_unfollows", params: { kind: "campfire", id: @channel.id, message_id: answer.id }, headers: headers, as: :json
    assert_response :created
    assert_equal @root.id, response.parsed_body["thread_root_id"]
    assert ThreadUnfollow.unfollowed?(@me, @root)

    delete "/api/v1/thread_unfollows", params: { kind: "campfire", id: @channel.id, message_id: @root.id }, headers: headers, as: :json
    assert_response :success
    assert_equal true, response.parsed_body["following"]
    assert_not ThreadUnfollow.unfollowed?(@me, @root)
  end
end
