require "application_system_test_case"

# #801 — la recherche globale atteint le chat et les pings. Une décision prise
# dans un salon était introuvable : l'index ne connaissait que la spine. Source
# de la capture de la PR.
class SearchConversationsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @other_one = users(:two)
    @other_one.update!(full_name: "Marie Dupont")
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    [ @user, @other_one ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    campfire = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    campfire.recordable.lines.create!(creator: @other_one,
      body: "On décide le sarrasin en deuxième rotation, après les fèves.")

    conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @other_one ])
    conversation.ping_messages.create!(creator: @other_one, body: "Tu confirmes le sarrasin pour jeudi ?")
  end

  test "la recherche remonte les lignes de chat et de ping, avec extrait et lien" do
    sign_in_as @user
    visit search_path(ancienne: 1, q: "sarrasin")

    assert_selector "[data-testid=search-conversations]"
    assert_selector "[data-testid=search-conversation-result]", count: 2
    assert_text "deuxième rotation"
    assert_text "Tu confirmes le sarrasin"
    screenshot_fullpage("801-recherche-conversations")

    # « Masquer les chats et les pings » les retire vraiment.
    visit search_path(ancienne: 1, q: "sarrasin", hide_chats: "1")
    assert_no_selector "[data-testid=search-conversations]"
  end
end
