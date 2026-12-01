require "test_helper"

# Dans le menu Terranova, cliquer une personne trouvée ouvre la Messagerie sur
# le ping avec elle — créé s'il n'existe pas, retrouvé s'il existe.
class JumpPersonPingTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @moi, hub: @hub).update!(role: "admin")
    @autre = User.create!(email_address: "mohammad-jump@example.org", password: "secret123!",
                          first_name: "Mohammad", last_name: "Jumpeur")
    Membership.find_or_create_by!(user: @autre, hub: @hub)
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  test "la personne trouvée est un bouton qui poste vers le ping, côté Messagerie" do
    get search_path(mode: "jump", q: "Jumpeur")
    assert_response :success
    assert_select "form[action='#{pings_path}']" do
      assert_select "input[name='user_id'][value='#{@autre.id}']"
      assert_select "input[name='from'][value='messagerie']"
      assert_select "button[data-testid='jump-person-ping']", text: /Mohammad/
    end
  end

  test "le clic crée le ping la première fois, puis retrouve le même" do
    assert_difference "PingConversation.count", 1 do
      post pings_path, params: { user_id: @autre.id, from: "messagerie" }
    end
    conversation = PingConversation.order(:id).last
    assert_redirected_to messagerie_ping_path(conversation)

    assert_no_difference "PingConversation.count" do
      post pings_path, params: { user_id: @autre.id, from: "messagerie" }
    end
    assert_redirected_to messagerie_ping_path(conversation)
  end

  test "moi-même, je ne suis pas cliquable" do
    get search_path(mode: "jump", q: @moi.email_address.split("@").first)
    assert_select "button[data-testid='jump-person-ping']", count: 0
  end
end
