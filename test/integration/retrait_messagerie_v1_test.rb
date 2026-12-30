require "test_helper"

# 2026-12 (décision de Michael) : la Messagerie v1 (`/messaging`) est retirée, la
# Messagerie React (`/app/messaging`) la remplace. Ce banc garde ce qui doit
# rester : aucune ancienne adresse ne tombe en 404 (lien d'e-mail, favori,
# notification d'hier), chacune mène à son équivalent React en gardant le hub
# et le message visé, et les deux portes v1 qui restent (« Écrire à… » et le
# rappel d'un message gardé) tiennent leurs droits.
class RetraitMessagerieV1Test < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
    end
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  CORRESPONDANCES = {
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

  CORRESPONDANCES.each do |ancienne, react|
    test "#{ancienne} mène à #{react}" do
      get ancienne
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
    assert_select "a[href=?]", Messagerie::Liens.accueil
    assert_select "#messagerie-panneau", false
  end

  test "le battement de présence répond toujours" do
    post presence_path, params: { ids: [ @autre.id ] }
    assert_response :success
  end

  test "le battement de présence répond la liste des personnes en ligne" do
    post presence_path, params: { ids: [ @autre.id ] }, as: :json
    assert_response :success
    assert_kind_of Array, JSON.parse(response.body)["en_ligne"]
  end

  test "le battement note ma présence et répond qui est en ligne, dans le hub seulement" do
    @moi.update_column(:last_seen_at, 2.minutes.ago)
    @autre.update_column(:last_seen_at, 1.minute.ago)
    etranger = User.create!(email_address: "ailleurs-en-ligne@exemple.org", password: "password-tiers-1234", full_name: "Eli Ailleurs")
    Membership.create!(user: etranger, hub: hubs(:catalunya), role: "member")
    etranger.update_column(:last_seen_at, 1.minute.ago)

    post presence_path, params: { ids: [ @autre.id, etranger.id ] }, as: :json
    assert_response :success
    assert_equal [ @autre.id ], response.parsed_body["en_ligne"], "un id d'un autre hub n'apprend rien"
    assert_operator @moi.reload.last_seen_at, :>, 10.seconds.ago, "le battement a noté ma présence"
  end

  test "le gabarit des pages v1 porte le battement de cœur" do
    get root_path(ancienne: 1)
    assert_response :success
    assert_select "[data-controller~=presence][data-presence-url-value='/presence']"
  end

  # « Écrire à… » (`POST /pings`) : la règle de permission est celle de l'API
  # (`User.pingable_by`), pas une copie.
  def tiers
    @tiers ||= User.create!(email_address: "tiers-v1@exemple.org", password: "password-tiers-1234", full_name: "Tiers Exemple").tap do |u|
      Membership.create!(user: u, hub: @hub, role: "member")
    end
  end

  def connecter(user)
    Membership.find_or_create_by!(user: user, hub: @hub).update!(role: "member")
    sign_in_as user
    post switch_hub_path(@hub)
  end

  test "« Écrire à… » : un non-admin sans projet commun est refusé" do
    connecter(@autre)
    assert_no_difference -> { PingConversation.count } do
      post pings_path, params: { user_id: tiers.id }
    end
    assert_redirected_to Messagerie::Liens.accueil
  end

  test "« Écrire à… » : avec un projet commun, la conversation s'ouvre dans la Messagerie" do
    connecter(@autre)
    projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @autre)
    [ @autre, tiers ].each { |u| projet.project_memberships.find_or_create_by!(user: u) }
    assert_difference -> { PingConversation.count }, 1 do
      post pings_path, params: { user_id: tiers.id }
    end
    assert_redirected_to Messagerie::Liens.direct(PingConversation.order(:id).last)
  end

  test "« Écrire à… » : un admin écrit à tout le hub, et un groupe peut porter un nom" do
    Membership.find_or_create_by!(user: @moi, hub: @hub).update!(role: "admin")
    post pings_path, params: { user_ids: [ @autre.id, tiers.id ], name: "Équipe verger" }
    conversation = PingConversation.order(:id).last
    assert_equal "Équipe verger", conversation.name
    assert_redirected_to Messagerie::Liens.direct(conversation)
  end

  test "« Écrire à… » : un utilisateur d'un autre hub est refusé, même à un admin" do
    Membership.find_or_create_by!(user: @moi, hub: @hub).update!(role: "admin")
    etranger = User.create!(email_address: "etranger-v1@exemple.org", password: "password-tiers-1234", full_name: "Etranger Exemple")
    Membership.create!(user: etranger, hub: hubs(:catalunya), role: "member")
    assert_no_difference -> { PingConversation.count } do
      post pings_path, params: { user_id: etranger.id }
    end
  end

  test "« Écrire à… » exige une connexion" do
    reset!
    assert_no_difference -> { PingConversation.count } do
      post pings_path, params: { user_id: @autre.id }
    end
    assert_response :redirect
  end
end
