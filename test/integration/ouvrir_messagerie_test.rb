require "test_helper"

# v2, les portes /ouvrir vers la Messagerie v1 sont toutes retirées : les vues
# (« Gardés de côté », « Fils », la liste) d'abord, puis un salon et un ping
# (le lien « Ancienne version » d'une conversation), quand la v2 a eu tous
# leurs gestes. Ce banc gèle leur absence.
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

  test "les portes d'un salon et d'un ping sont retirées : la v2 a tous leurs gestes" do
    get "/ouvrir/salon/#{salon(@ailleurs).id}"
    assert_response :not_found
    mien = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    get "/ouvrir/ping/#{mien.id}?fil=12"
    assert_response :not_found
  end

  test "la porte des vues de la Messagerie est retirée : la v2 les a" do
    get "/ouvrir/messagerie/#{@hub.id}?vue=saved"
    assert_response :not_found
  end
end
