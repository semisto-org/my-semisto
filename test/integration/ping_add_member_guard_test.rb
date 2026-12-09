require "test_helper"

# #890 — la garde de « Ajouter quelqu'un », côté SERVEUR.
#
# Le bouton du menu ··· est désormais désactivé tant que personne n'est choisi,
# mais un garde qui ne vit qu'en HTML n'en est pas un : ce menu n'est pas le seul
# chemin vers cette route. Avant, `pingable_users.find("")` levait
# `RecordNotFound` et l'utilisateur recevait un 404 — un refus déguisé en page
# cassée.
class PingAddMemberGuardTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @autre = users(:two)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    @conversation = PingConversation.create!(hub: @hub, name: "Chantier de septembre")
    @conversation.add_participant!(@user)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "un choix vide est refusé lisiblement, sans 404 ni participant ajouté" do
    assert_no_difference "@conversation.participants.count" do
      post add_member_ping_path(@conversation), params: { user_id: "" }
    end
    assert_redirected_to messagerie_ping_path(@conversation)
    refute_nil flash[:alert], "l'utilisateur doit VOIR le refus"
  end

  test "un choix réel ajoute toujours la personne — non-régression" do
    assert_difference "@conversation.reload.participants.count", 1 do
      post add_member_ping_path(@conversation), params: { user_id: @autre.id }
    end
    assert_redirected_to messagerie_ping_path(@conversation)
  end

  test "une couverture vide ne change rien et ne casse rien" do
    # C'est exactement ce que produisait le clic sur « Couverture » sans image :
    # le contrôleur doit continuer à l'encaisser sans erreur, même si l'écran ne
    # permet plus de le déclencher.
    patch ping_path(@conversation), params: { ping_conversation: { cover: "" } }
    assert_response :redirect
    refute @conversation.reload.cover.attached?
  end
end
