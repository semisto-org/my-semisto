require "test_helper"

# 2026-12 (décision de Michael) : la Messagerie v1 (`/messaging`) est retirée, la
# Messagerie React (`/app/messaging`) la remplace. Ce banc garde ce qui doit
# rester : aucune ancienne adresse ne tombe en 404 (lien d'e-mail, favori,
# notification d'hier), chacune mène à son équivalent React en gardant le hub
# et le message visé, et les deux portes v1 qui restent (« Écrire à… » et le
# rappel d'un message gardé) tiennent leurs droits.
class MessagingV1RemovalTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
    end
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  MAPPINGS = {
    "/messaging" => "/app/messaging",
    "/messaging?hub=3" => "/app/messaging?hub=3",
    "/messaging/channels/new" => "/app/messaging",
    "/messaging/threads" => "/app/messaging/threads",
    "/messaging/threads?hub=3" => "/app/messaging/threads?hub=3",
    "/messaging/saved" => "/app/messaging/saved",
    "/messaging/saved?status=completed" => "/app/messaging/saved?status=completed",
    "/messaging/channels/42" => "/app/messaging/channel/42",
    "/messaging/channels/42?around=7&hub=3&reply_to=9" => "/app/messaging/channel/42?hub=3&message=7",
    "/messaging/channels/42?message=7" => "/app/messaging/channel/42?message=7",
    "/messaging/channels/42/search" => "/app/messaging/channel/42",
    "/messaging/channels/42/older" => "/app/messaging/channel/42",
    "/messaging/channels/42/threads/9" => "/app/messaging/channel/42/thread/9",
    "/messaging/pings/17" => "/app/messaging/direct/17",
    "/messaging/pings/17?around=5" => "/app/messaging/direct/17?message=5",
    "/messaging/pings/17/search" => "/app/messaging/direct/17",
    "/messaging/pings/17/older" => "/app/messaging/direct/17",
    "/messaging/pings/17/threads/9" => "/app/messaging/direct/17/thread/9"
  }.freeze

  MAPPINGS.each do |former, react|
    test "#{former} mène à #{react}" do
      get former
      assert_redirected_to react
    end
  end

  test "une query forgée n'entre pas dans l'adresse de redirection" do
    get "/messaging/channels/42", params: { around: "7\r\nX: y", hub: "<script>" }
    assert_redirected_to "/app/messaging/channel/42"
  end

  test "l'ancienne page des chatbots d'un salon mène à son écran React" do
    get "/campfires/42/chatbots"
    assert_redirected_to "/app/chats/42/chatbots"
  end

  test "la My Bar mène à la Messagerie React" do
    get root_path(ancienne: 1)
    assert_response :success
    assert_select "a[href=?]", MessagingHub::Links.accueil
    assert_select "#messagerie-panneau", false
  end

  test "le battement de présence répond toujours" do
    post presence_path, params: { ids: [ @other_one.id ] }
    assert_response :success
  end

  test "le battement de présence répond la liste des personnes en ligne" do
    post presence_path, params: { ids: [ @other_one.id ] }, as: :json
    assert_response :success
    assert_kind_of Array, JSON.parse(response.body)["en_ligne"]
  end

  test "le battement note ma présence et répond qui est en ligne, dans le hub seulement" do
    @me.update_column(:last_seen_at, 2.minutes.ago)
    @other_one.update_column(:last_seen_at, 1.minute.ago)
    foreign = User.create!(email_address: "ailleurs-en-ligne@exemple.org", password: "password-tiers-1234", full_name: "Eli Ailleurs")
    Membership.create!(user: foreign, hub: hubs(:catalunya), role: "member")
    foreign.update_column(:last_seen_at, 1.minute.ago)

    post presence_path, params: { ids: [ @other_one.id, foreign.id ] }, as: :json
    assert_response :success
    assert_equal [ @other_one.id ], response.parsed_body["en_ligne"], "un id d'un autre hub n'apprend rien"
    assert_operator @me.reload.last_seen_at, :>, 10.seconds.ago, "le battement a noté ma présence"
  end

  test "le gabarit des pages v1 porte le battement de cœur" do
    get root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-controller~=presence][data-presence-url-value='/presence']"
  end

  # « Écrire à… » (`POST /pings`) : la règle de permission est celle de l'API
  # (`User.pingable_by`), pas une copie.
  def tiers
    @third_party ||= User.create!(email_address: "tiers-v1@exemple.org", password: "password-tiers-1234", full_name: "Tiers Exemple").tap do |u|
      Membership.create!(user: u, hub: @hub, role: "member")
    end
  end

  def sign_in(user)
    Membership.find_or_create_by!(user: user, hub: @hub).update!(role: "member")
    sign_in_as user
    post switch_hub_path(@hub)
  end

  test "« Écrire à… » : un non-admin sans projet commun est refusé" do
    sign_in(@other_one)
    assert_no_difference -> { PingConversation.count } do
      post pings_path, params: { user_id: tiers.id }
    end
    assert_redirected_to MessagingHub::Links.accueil
  end

  test "« Écrire à… » : avec un projet commun, la conversation s'ouvre dans la Messagerie" do
    sign_in(@other_one)
    project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @other_one)
    [ @other_one, tiers ].each { |u| project.project_memberships.find_or_create_by!(user: u) }
    assert_difference -> { PingConversation.count }, 1 do
      post pings_path, params: { user_id: tiers.id }
    end
    assert_redirected_to MessagingHub::Links.direct(PingConversation.order(:id).last)
  end

  test "« Écrire à… » : un admin écrit à tout le hub, et un groupe peut porter un nom" do
    Membership.find_or_create_by!(user: @me, hub: @hub).update!(role: "admin")
    post pings_path, params: { user_ids: [ @other_one.id, tiers.id ], name: "Équipe verger" }
    conversation = PingConversation.order(:id).last
    assert_equal "Équipe verger", conversation.name
    assert_redirected_to MessagingHub::Links.direct(conversation)
  end

  test "« Écrire à… » : un utilisateur d'un autre hub est refusé, même à un admin" do
    Membership.find_or_create_by!(user: @me, hub: @hub).update!(role: "admin")
    foreign = User.create!(email_address: "etranger-v1@exemple.org", password: "password-tiers-1234", full_name: "Etranger Exemple")
    Membership.create!(user: foreign, hub: hubs(:catalunya), role: "member")
    assert_no_difference -> { PingConversation.count } do
      post pings_path, params: { user_id: foreign.id }
    end
  end

  test "« Écrire à… » exige une connexion" do
    reset!
    assert_no_difference -> { PingConversation.count } do
      post pings_path, params: { user_id: @other_one.id }
    end
    assert_response :redirect
  end
end
