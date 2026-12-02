require "test_helper"

# v2, la porte /ouvrir vers la Messagerie v1 (salon, ping, vues). Ce que ce banc gèle :
# - le hub de l'objet passe dans la session, puis la Messagerie v1 l'ouvre ;
# - un salon à la corbeille, d'un hub qui n'est pas le mien, ou dont le hub a
#   éteint le Chat : 404 ; un salon d'un projet sur invitation se lit, comme en v1 ;
# - le ping d'autrui : 404 ; `fil` mène au fil ;
# - « Gardés de côté », « Fils » et la liste, dans un de mes hubs seulement.
class OuvrirMessagerieTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @ailleurs = hubs(:catalunya)
    sign_in_as @moi
  end

  def salon(hub, membre: true)
    Current.set(user: @autre, hub: hub) do
      Membership.find_or_create_by!(user: @autre, hub: hub) { |m| m.role = "member" }
      p = Project.create!(hub: hub, name: "Verger", kind: "circle", creator: @autre, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.project_memberships.create!(user: @moi) if membre
      p.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    end
  end

  test "un salon d'un autre de mes hubs : son hub passe dans la session, puis le salon s'ouvre, fil compris" do
    assert @moi.memberships.exists?(hub: @ailleurs)
    s = salon(@ailleurs)
    ligne = Current.set(user: @autre, hub: @ailleurs) { s.recordable.lines.create!(creator: @autre, body: "Racine") }

    get "/ouvrir/salon/#{s.id}"
    assert_redirected_to "/messaging/channels/#{s.id}"
    assert_equal @ailleurs.id, session[:hub_id]
    follow_redirect!
    assert_response :success

    get "/ouvrir/salon/#{s.id}?fil=#{ligne.id}"
    assert_redirected_to "/messaging/channels/#{s.id}/threads/#{ligne.id}"
  end

  test "un salon d'un projet sur invitation où je ne suis pas s'ouvre, comme en v1" do
    s = salon(@hub, membre: false)
    get "/ouvrir/salon/#{s.id}"
    assert_redirected_to "/messaging/channels/#{s.id}"
  end

  test "un salon à la corbeille, d'un hub qui n'est pas le mien, ou au Chat éteint : 404" do
    jete = salon(@hub)
    jete.update_columns(status: "trashed")
    get "/ouvrir/salon/#{jete.id}"
    assert_response :not_found

    eteint = salon(@hub)
    @hub.update!(disabled_tools: [ "campfire" ])
    get "/ouvrir/salon/#{eteint.id}"
    assert_response :not_found
    @hub.update!(disabled_tools: [])

    etranger = salon(@ailleurs)
    memberships(:one_catalunya).delete
    get "/ouvrir/salon/#{etranger.id}"
    assert_response :not_found
    assert_not_equal @ailleurs.id, session[:hub_id], "le hub étranger n'entre pas dans la session"
  end

  test "un de mes pings s'ouvre dans son hub ; celui des autres, 404" do
    Membership.find_or_create_by!(user: @autre, hub: @ailleurs) { |m| m.role = "member" }
    mien = PingConversation.one_on_one(hub: @ailleurs, users: [ @moi, @autre ])
    get "/ouvrir/ping/#{mien.id}?fil=12"
    assert_redirected_to "/messaging/pings/#{mien.id}/threads/12"
    assert_equal @ailleurs.id, session[:hub_id]

    tiers = User.create!(email_address: "tiers@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    autre = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])
    get "/ouvrir/ping/#{autre.id}"
    assert_response :not_found
  end

  test "les vues de la Messagerie, dans un de mes hubs seulement" do
    get "/ouvrir/messagerie/#{@ailleurs.id}?vue=saved"
    assert_redirected_to "/messaging/saved"
    assert_equal @ailleurs.id, session[:hub_id]
    get "/ouvrir/messagerie/#{@hub.id}?vue=threads"
    assert_redirected_to "/messaging/threads"
    get "/ouvrir/messagerie/#{@hub.id}"
    assert_redirected_to "/messaging?liste=1"

    memberships(:one_catalunya).delete
    get "/ouvrir/messagerie/#{@ailleurs.id}?vue=saved"
    assert_response :not_found
  end
end
