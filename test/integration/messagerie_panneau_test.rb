require "test_helper"

# La Messagerie EN PANNEAU (Michael, 2026-10-07) — le contrat serveur. Le
# navigateur prouve l'ouverture et la fermeture (`test/system/
# messagerie_panneau_test.rb`) ; ici : la page rendue DANS le cadre n'a pas de
# chrome, la même adresse hors du cadre en a toujours un, et le repère survit
# à la redirection du premier chargement.
class MessageriePanneauTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    sign_in_as @user
    post switch_hub_path(@hub)
    @ami = User.create!(email_address: "ami-panneau-int@terranova.test",
                        password: "password-ami-1234", full_name: "Ami Cadre")
    Membership.create!(user: @ami, hub: @hub, role: "member")
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @ami ])
  end

  test "toute page porte l'hôte du panneau, et le bouton Pings reste un lien vers la Messagerie" do
    get root_path
    assert_select "#messagerie-panneau[hidden] iframe[data-testid=messagerie-panneau-cadre]", 1
    assert_select "#messagerie-panneau[data-messagerie-panneau-url-value=?]", messagerie_path(nouveau: 1, panneau: 1)
    assert_select "a#my_bar_pings[href=?]", messagerie_path(nouveau: 1)
  end

  test "dans le cadre, la Messagerie se rend sans en-tête ni My Bar" do
    get messagerie_path(liste: 1, panneau: 1)
    assert_response :success
    assert_select "[data-testid=messagerie-sommaire]"
    assert_select "body[data-controller~=messagerie-dans-panneau]"
    assert_select ".tn-my-bar", 0
    assert_select "header", 0
    assert_select "#messagerie-panneau", 0, "pas de panneau dans le panneau"
    assert_select "main.tn-plein-ecran", 0, "pas de réserve pour une My Bar absente"
  end

  test "les visites Turbo du cadre se reconnaissent à leur en-tête" do
    get messagerie_ping_path(@conversation), headers: { "X-Panneau-Messagerie" => "1" }
    assert_response :success
    assert_select "[data-testid=ping-room]"
    assert_select ".tn-my-bar", 0
  end

  test "hors du cadre, la même adresse reste une page entière" do
    get messagerie_ping_path(@conversation)
    assert_response :success
    assert_select ".tn-my-bar", 1
    assert_select "main.tn-plein-ecran", 1
    assert_select "body[data-controller~=messagerie-dans-panneau]", 0
  end

  test "le repère ne vaut que pour la Messagerie" do
    get root_path, headers: { "X-Panneau-Messagerie" => "1" }
    assert_select ".tn-my-bar", 1
  end

  test "la redirection du premier chargement garde le repère" do
    get messagerie_ping_path(@conversation)
    get messagerie_path(nouveau: 1, panneau: 1)
    assert_redirected_to messagerie_ping_path(@conversation, panneau: 1)
  end
end
