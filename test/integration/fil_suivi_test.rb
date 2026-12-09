require "test_helper"

# « Ne plus suivre ce fil » (Michael, 2026-10-28, « comme sur Slack ») : les
# réponses ne notifient plus qui a cessé de suivre, une @mention passe quand
# même, répondre dans le fil le fait suivre de nouveau. Côté API :
# POST/DELETE /thread_unfollows (le bouton du panneau de la Messagerie React).
class FilSuiviTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    @projet.project_memberships.create!(user: @autre)
    @salon = @projet.install_tool!(kind: "campfire", name: "Chat", creator: @moi).root_recording
    @lignes = @salon.recordable.lines
    @racine = @lignes.create!(creator: @autre, body: "On plante quand les poiriers ?")
    @lignes.create!(creator: @moi, body: "Jeudi ?", thread_parent: @racine)
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  test "ne plus suivre : les réponses ne me notifient plus, et suivre de nouveau les rétablit" do
    ThreadUnfollow.unfollow!(@moi, @racine)
    assert ThreadUnfollow.unfollowed?(@moi, @racine)

    Notification.delete_all
    @lignes.create!(creator: @autre, body: "Oui, 9 h", thread_parent: @racine, also_in_channel: false)
    assert_not Notification.where(recording: @salon, recipient: @moi).exists?, "un fil qu'on ne suit plus ne notifie plus"
    assert_not_includes @racine.participants_du_fil, @moi

    ThreadUnfollow.follow!(@moi, @racine)
    assert_not ThreadUnfollow.unfollowed?(@moi, @racine)
    Notification.delete_all
    @lignes.create!(creator: @autre, body: "Ou vendredi", thread_parent: @racine, also_in_channel: false)
    assert Notification.where(recording: @salon, recipient: @moi).exists?, "suivi de nouveau, le fil notifie"
  end

  test "une @mention passe quand même" do
    ThreadUnfollow.unfollow!(@moi, @racine)
    Notification.delete_all
    @lignes.create!(creator: @autre, body: "@#{@moi.handle} tu confirmes ?", thread_parent: @racine, also_in_channel: false)
    assert Notification.where(recipient: @moi).exists?, "la mention nominative notifie"
  end

  test "répondre dans le fil le fait suivre de nouveau" do
    ThreadUnfollow.unfollow!(@moi, @racine)
    entetes = { "Authorization" => "Bearer #{ApiToken.create!(user: @moi, hub: @hub, name: "fils", scopes: %w[projecto]).raw_token}" }
    post "/api/v1/recordings/#{@salon.id}/lines", params: { body: "Finalement jeudi", thread_parent_id: @racine.id }, headers: entetes, as: :json
    assert_response :created
    assert_not ThreadUnfollow.unfollowed?(@moi, @racine)
  end

  test "dans un message direct aussi" do
    ping = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    racine = ping.ping_messages.create!(creator: @autre, body: "Le devis ?")
    ping.ping_messages.create!(creator: @moi, body: "Demain", thread_parent: racine)
    ThreadUnfollow.unfollow!(@moi, racine)
    assert ThreadUnfollow.unfollowed?(@moi, racine)
    reponse = ping.ping_messages.create!(creator: @autre, body: "Merci", thread_parent: racine, also_in_channel: false)
    assert_not_includes reponse.notification_recipients, @moi
  end

  test "API : ne plus suivre puis suivre de nouveau" do
    entetes = { "Authorization" => "Bearer #{ApiToken.create!(user: @moi, hub: @hub, name: "fils", scopes: %w[projecto]).raw_token}" }
    reponse = @racine.thread_replies.first
    post "/api/v1/thread_unfollows", params: { kind: "campfire", id: @salon.id, message_id: reponse.id }, headers: entetes, as: :json
    assert_response :created
    assert_equal @racine.id, response.parsed_body["thread_root_id"]
    assert ThreadUnfollow.unfollowed?(@moi, @racine)

    delete "/api/v1/thread_unfollows", params: { kind: "campfire", id: @salon.id, message_id: @racine.id }, headers: entetes, as: :json
    assert_response :success
    assert_equal true, response.parsed_body["following"]
    assert_not ThreadUnfollow.unfollowed?(@moi, @racine)
  end
end
