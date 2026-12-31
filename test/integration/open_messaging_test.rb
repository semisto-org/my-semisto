require "test_helper"

# v2, les portes /ouvrir vers la Messagerie v1 sont toutes retirées : les vues
# (« Gardés de côté », « Fils », la liste) d'abord, puis un salon et un ping
# (le lien « Ancienne version » d'une conversation), quand la v2 a eu tous
# leurs gestes. Ce banc gèle leur absence.
class OpenMessagingTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    @elsewhere = hubs(:catalunya)
    sign_in_as @me
  end

  def salon(hub, membre: true)
    Current.set(user: @other_one, hub: hub) do
      Membership.find_or_create_by!(user: @other_one, hub: hub) { |m| m.role = "member" }
      p = Project.create!(hub: hub, name: "Verger", kind: "circle", creator: @other_one, access: "invite_only")
      p.project_memberships.create!(user: @other_one)
      p.project_memberships.create!(user: @me) if membre
      p.install_tool!(kind: "campfire", name: "Chat", creator: @other_one).root_recording
    end
  end

  test "les portes d'un salon et d'un ping sont retirées : la v2 a tous leurs gestes" do
    get "/open/salon/#{salon(@elsewhere).id}"
    assert_response :not_found
    mine = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    get "/open/ping/#{mine.id}?fil=12"
    assert_response :not_found
  end

  test "la porte des vues de la Messagerie est retirée : la v2 les a" do
    get "/open/messagerie/#{@hub.id}?vue=saved"
    assert_response :not_found
  end
end
