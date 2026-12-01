require "test_helper"

# « Ne plus suivre ce fil » (Michael, 2026-10-28, « comme sur Slack ») : les
# réponses ne notifient plus qui a cessé de suivre, une @mention passe quand
# même, répondre dans le fil le fait suivre de nouveau, le fil quitte la vue
# « Fils ». Côté écran : le bouton du panneau et son bandeau. Côté API :
# POST/DELETE /thread_unfollows.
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

  test "ne plus suivre : le bouton, le bandeau, et les réponses ne me notifient plus" do
    get messagerie_salon_fil_path(@salon, @racine)
    assert_select "[data-testid=fil-suivi]", text: /Ne plus suivre/
    assert_select "[data-testid=fil-non-suivi]", 0

    post messagerie_salon_fil_unfollow_path(@salon, @racine)
    assert_redirected_to messagerie_salon_fil_path(@salon, @racine)
    assert ThreadUnfollow.unfollowed?(@moi, @racine)
    follow_redirect!
    assert_select "[data-testid=fil-suivi]", text: /Suivre le fil/
    assert_select "[data-testid=fil-non-suivi]", text: /Tu ne suis plus ce fil/

    Notification.delete_all
    @lignes.create!(creator: @autre, body: "Oui, 9 h", thread_parent: @racine, also_in_channel: false)
    assert_not Notification.where(recording: @salon, recipient: @moi).exists?, "un fil qu'on ne suit plus ne notifie plus"
    assert_not_includes @racine.participants_du_fil, @moi

    delete messagerie_salon_fil_unfollow_path(@salon, @racine)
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
    post campfire_campfire_lines_path(@salon), params: { campfire_line: { body: "Finalement jeudi", thread_parent_id: @racine.id } },
                                               headers: { "Referer" => "http://www.example.com#{messagerie_salon_fil_path(@salon, @racine)}" }
    assert_not ThreadUnfollow.unfollowed?(@moi, @racine)
  end

  test "un fil qu'on ne suit plus quitte la vue Fils" do
    @lignes.create!(creator: @autre, body: "Oui, 9 h", thread_parent: @racine)
    get messagerie_fils_path
    assert_select "[data-testid=messagerie-fil]", 1
    ThreadUnfollow.unfollow!(@moi, @racine)
    get messagerie_fils_path
    assert_select "[data-testid=messagerie-fil]", 0
  end

  test "dans un message direct aussi, et un fil d'ailleurs est un 404" do
    ping = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    racine = ping.ping_messages.create!(creator: @autre, body: "Le devis ?")
    ping.ping_messages.create!(creator: @moi, body: "Demain", thread_parent: racine)
    post messagerie_ping_fil_unfollow_path(ping, racine)
    assert_redirected_to messagerie_ping_fil_path(ping, racine)
    assert ThreadUnfollow.unfollowed?(@moi, racine)
    reponse = ping.ping_messages.create!(creator: @autre, body: "Merci", thread_parent: racine, also_in_channel: false)
    assert_not_includes reponse.notification_recipients, @moi

    post messagerie_salon_fil_unfollow_path(@salon, racine.id + 10_000)
    assert_response :not_found
  end

  test "qui n'a rien écrit dans le fil ne voit pas le bouton" do
    tiers_racine = @lignes.create!(creator: @autre, body: "Autre sujet")
    @lignes.create!(creator: @autre, body: "Seul", thread_parent: tiers_racine)
    get messagerie_salon_fil_path(@salon, tiers_racine)
    assert_select "[data-testid=fil-panneau]"
    assert_select "[data-testid=fil-suivi]", 0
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
