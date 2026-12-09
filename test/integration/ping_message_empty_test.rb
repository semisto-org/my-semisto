require "test_helper"

# #867 — le 422 MUET, remonté par Sentry le 2026-08-24.
#
# Deux issues qui sont le même incident vu des deux bouts :
#   · TERRANOVA-2026-V — ActiveRecord::RecordInvalid, « Body doit être rempli »,
#     dans PingMessagesController#create ;
#   · TERRANOVA-2026-B — « la réponse (422) ne contenait pas le
#     <turbo-frame id="ping_quick_reply"> », 3 utilisateurs.
#
# Autrement dit : un message vide partait, le modèle le refusait, `save!` levait,
# Rails rendait sa page d'erreur — et Turbo, qui attendait SON cadre, jetait la
# réponse sans rien afficher. L'utilisateur ne voyait rien du tout.
class PingMessageEmptyTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @autre = users(:two)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @autre ])
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "un message vide redirige avec un refus lisible" do
    assert_no_difference "@conversation.ping_messages.count" do
      post ping_ping_messages_path(@conversation), params: { ping_message: { body: "" } }
    end
    assert_redirected_to messagerie_ping_path(@conversation)
    refute_nil flash[:alert]
  end

  test "un vrai message part toujours — non-régression" do
    assert_difference "@conversation.ping_messages.count", 1 do
      post ping_ping_messages_path(@conversation), params: { ping_message: { body: "bonjour" } }
    end
    assert_response :redirect
  end
end
