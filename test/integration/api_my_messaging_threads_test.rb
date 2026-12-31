require "test_helper"

# v2, la Messagerie en React : FILS ET « GARDÉS DE CÔTÉ ». Ce que ce banc gèle :
# - le panneau d'un fil : la racine cherchée DANS la conversation (une réponse
#   ouvre le fil de sa racine), ses réponses, le suivi ; un salon que je ne
#   vois pas, le ping d'autrui, un autre hub sont des 404 ;
# - répondre dans le fil par la porte v2 : « aussi dans le canal » coché par
#   défaut, refusable ; une racine d'une autre conversation est un 404 ;
#   l'auteur de la racine est notifié comme en v1 ;
# - la vue « Fils », ses non-lus, et le marquage du fil ;
# - les marques « Gardé de côté » : le repère sur le message, et la liste de
#   l'API qui ne montre plus un message devenu inaccessible.
class ApiMyMessagingThreadsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update_column(:role, "member")
    @other_one.update!(first_name: "Julie", last_name: "Exemple")
    @outside = User.create!(email_address: "dehors-fils@exemple.org", password: "motdepasse-123", first_name: "Hors", last_name: "Projet")
    Membership.create!(user: @outside, hub: @hub, role: "member")
    @projet = new_project("Verger", [ @other_one, @me ])
    @channel = channel_of(@projet)
    @root = Current.set(user: @other_one, hub: @hub) { @channel.recordable.lines.create!(creator: @other_one, body: "On plante samedi ?") }
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def new_project(name, members)
    Current.set(user: members.first, hub: @hub) do
      p = Project.create!(hub: @hub, name: name, kind: "circle", creator: members.first, access: "invite_only")
      members.each { |u| p.project_memberships.create!(user: u) }
      p
    end
  end

  def channel_of(project)
    Current.set(user: project.creator, hub: @hub) { project.install_tool!(kind: "campfire", name: "Chat", creator: project.creator).root_recording }
  end

  def json = JSON.parse(response.body)
  def answer(**params) = post("/api/v1/my/messaging/channels/#{@channel.id}/messages", params:, headers: ORIGIN, as: :json)

  test "répondre dans le fil : aussi dans le canal par défaut, l'auteur de la racine est notifié" do
    assert_difference -> { Notification.where(recipient: @other_one).count }, 1 do
      answer(rich_body: "<p>Oui, à 9 h</p>", thread_parent_id: @root.id)
    end
    assert_response :created
    answer = CampfireLine.find(json.dig("message", "id"))
    assert_equal @root.id, answer.thread_parent_id
    assert answer.also_in_channel
    assert_equal @root.id, json.dig("message", "fil_racine_id")

    answer(rich_body: "<p>Seulement dans le fil</p>", thread_parent_id: @root.id, also_in_channel: false)
    assert_not CampfireLine.find(json.dig("message", "id")).also_in_channel

    get "/api/v1/my/messaging/channels/#{@channel.id}"
    stream = json["messages"].map { _1["corps"] }
    assert_includes stream, "Oui, à 9 h"
    assert_not_includes stream, "Seulement dans le fil"
    root = json["messages"].find { _1["id"] == @root.id }
    assert_equal 2, root["reponses"]
    assert_equal [ "Léa Martin" ].size, root["derniers_repondants"].size
    assert root["derniere_reponse_at"]
  end

  test "une réponse à une réponse se rattache à la racine ; une racine d'ailleurs est un 404" do
    answer(rich_body: "<p>Première</p>", thread_parent_id: @root.id)
    first = json.dig("message", "id")
    answer(rich_body: "<p>Seconde</p>", thread_parent_id: first)
    assert_equal @root.id, CampfireLine.find(json.dig("message", "id")).thread_parent_id

    elsewhere = channel_of(new_project("Ailleurs", [ @me ]))
    foreign = Current.set(user: @me, hub: @hub) { elsewhere.recordable.lines.create!(creator: @me, body: "Ailleurs") }
    assert_no_difference -> { CampfireLine.count } do
      answer(rich_body: "<p>Fuite</p>", thread_parent_id: foreign.id)
    end
    assert_response :not_found

    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { rich_body: "<p>x</p>", thread_parent_id: @root.id }, headers: ORIGIN, as: :json
    assert_response :not_found
  end

  test "le panneau du fil : racine, réponses, suivi ; une réponse ouvre le fil de sa racine" do
    answer(rich_body: "<p>Oui</p>", thread_parent_id: @root.id)
    answer = json.dig("message", "id")
    get "/api/v1/my/messaging/channels/#{@channel.id}/threads/#{answer}"
    assert_response :success
    assert_equal @root.id, json.dig("racine", "id")
    assert_equal [ "Oui" ], json["reponses"].map { _1["corps"] }
    assert json["suivi"]
    assert json["concerne"]
    assert_equal "canal", json.dig("conversation", "lieu")

    post "/api/v1/thread_unfollows", params: { kind: "campfire", id: @channel.id, message_id: @root.id }, headers: ORIGIN, as: :json
    assert_response :created
    get "/api/v1/my/messaging/channels/#{@channel.id}/threads/#{@root.id}"
    assert_not json["suivi"]
    assert json["concerne"]
  end

  # Pas de projet secret (#1170) : un salon se lit sans en être membre. Ce qui
  # ne se lit plus, c'est un salon à la corbeille (ou d'un outil éteint).
  test "un fil d'un salon que je ne vois pas, le ping d'autrui, un autre hub : 404" do
    compta = channel_of(new_project("Compta", [ @other_one ]))
    secret = Current.set(user: @other_one, hub: @hub) { compta.recordable.lines.create!(creator: @other_one, body: "Secret") }
    compta.update_columns(status: "trashed")
    get "/api/v1/my/messaging/channels/#{compta.id}/threads/#{secret.id}"
    assert_response :not_found
    post "/api/v1/my/messaging/channels/#{compta.id}/threads/#{secret.id}/read", headers: ORIGIN
    assert_response :not_found
    get "/api/v1/my/messaging/channels/#{@channel.id}/threads/#{secret.id}"
    assert_response :not_found

    their = PingConversation.one_on_one(hub: @hub, users: [ @other_one, @outside ])
    word = their.ping_messages.create!(creator: @other_one, body: "Entre nous")
    get "/api/v1/my/messaging/pings/#{their.id}/threads/#{word.id}"
    assert_response :not_found

    elsewhere = hubs(:catalunya)
    Membership.find_or_create_by!(user: @me, hub: elsewhere) { |m| m.role = "member" }
    get "/api/v1/my/messaging/channels/#{@channel.id}/threads/#{@root.id}", headers: { "X-Hub-Id" => elsewhere.id.to_s }
    assert_response :not_found
  end

  test "un fil de ping : répondre, lire, et la vue Fils compte ses non-lus" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    root = conv.ping_messages.create!(creator: @me, body: "Tu viens ?")
    Current.set(user: @other_one, hub: @hub) { conv.ping_messages.create!(creator: @other_one, body: "Oui", thread_parent: root, also_in_channel: false) }

    get "/api/v1/my/messaging/threads"
    assert_response :success
    thread = json["fils"].find { _1["racine_id"] == root.id }
    assert_equal "direct", thread["lieu"]
    assert_equal conv.id, thread["conversation_id"]
    assert_equal 1, thread["non_lus"]

    post "/api/v1/my/messaging/pings/#{conv.id}/threads/#{root.id}/read", headers: ORIGIN
    assert_response :no_content
    get "/api/v1/my/messaging/threads"
    assert_equal 0, json["fils"].find { _1["racine_id"] == root.id }["non_lus"]

    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { rich_body: "<p>Super</p>", thread_parent_id: root.id, also_in_channel: false }, headers: ORIGIN, as: :json
    assert_response :created
    get "/api/v1/my/messaging/pings/#{conv.id}/threads/#{root.id}"
    assert_equal %w[Oui Super], json["reponses"].map { _1["corps"] }
  end

  test "gardé de côté : le repère sur le message, et la liste ne montre pas un salon devenu inaccessible" do
    post "/api/v1/my/saved_messages", params: { kind: "campfire", message_id: @root.id }, headers: ORIGIN, as: :json
    assert_response :created
    guard = json.dig("saved_message", "id")
    assert_equal "Verger", json.dig("saved_message", "channel_name")

    get "/api/v1/my/messaging/channels/#{@channel.id}"
    assert_equal guard, json["messages"].find { _1["id"] == @root.id }["garde_id"]
    get "/api/v1/my/messaging"
    assert_equal 1, json.dig("messagerie", "gardes_a_traiter")

    get "/api/v1/my/saved_messages"
    assert_equal [ guard ], json["saved_messages"].map { _1["id"] }

    @channel.update_columns(status: "trashed")
    get "/api/v1/my/saved_messages"
    assert_empty json["saved_messages"]
    get "/api/v1/my/saved_messages/#{guard}"
    assert_response :not_found
  end

  test "une réponse gardée qui est restée dans le fil donne sa racine" do
    answer(rich_body: "<p>Dans le fil</p>", thread_parent_id: @root.id, also_in_channel: false)
    post "/api/v1/my/saved_messages", params: { kind: "campfire", message_id: json.dig("message", "id") }, headers: ORIGIN, as: :json
    assert_equal @root.id, json.dig("saved_message", "thread_root_id")
  end

  test "une marque devenue illisible ne se traite ni ne devient tâche (salon supprimé, conversation quittée) ; elle se retire" do
    post "/api/v1/my/saved_messages", params: { kind: "campfire", message_id: @root.id }, headers: ORIGIN, as: :json
    channel = json.dig("saved_message", "id")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    message = Current.set(user: @other_one, hub: @hub) { conv.ping_messages.create!(creator: @other_one, body: "Secret du direct") }
    post "/api/v1/my/saved_messages", params: { kind: "ping", message_id: message.id }, headers: ORIGIN, as: :json
    direct = json.dig("saved_message", "id")

    @channel.update_columns(status: "trashed")
    conv.remove_participant!(@me)

    [ channel, direct ].each do |guard|
      patch "/api/v1/my/saved_messages/#{guard}", params: { saved_message: { completed: true } }, headers: ORIGIN, as: :json
      assert_response :not_found
      assert_not_includes response.body, "Secret"
      post "/api/v1/my/saved_messages/#{guard}/task", headers: ORIGIN, as: :json
      assert_response :not_found
      assert_nil SavedMessage.find(guard).completed_at
    end
    assert_no_difference -> { PersonalReminder.count } do
      post "/api/v1/my/saved_messages/#{direct}/task", headers: ORIGIN, as: :json
    end

    delete "/api/v1/my/saved_messages/#{direct}", headers: ORIGIN
    assert_response :no_content
  end

  test "la liste mêle salons et directs, préchargés ; les repères ne valent que dans ce hub" do
    post "/api/v1/my/saved_messages", params: { kind: "campfire", message_id: @root.id }, headers: ORIGIN, as: :json
    conv = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    message = conv.ping_messages.create!(creator: @other_one, body: "Le devis")
    post "/api/v1/my/saved_messages", params: { kind: "ping", message_id: message.id }, headers: ORIGIN, as: :json
    get "/api/v1/my/saved_messages"
    assert_response :success
    assert_equal %w[campfire ping].sort, json["saved_messages"].map { _1["kind"] }.sort

    SavedMessage.where(user: @me).update_all(hub_id: Hub.where.not(id: @hub.id).first!.id)
    get "/api/v1/my/messaging/channels/#{@channel.id}"
    assert_nil json["messages"].find { _1["id"] == @root.id }["garde_id"]
  end

  test "also_in_channel « 0 » vaut non, comme le formulaire v1" do
    answer(rich_body: "<p>Rien que le fil</p>", thread_parent_id: @root.id, also_in_channel: "0")
    assert_response :created
    assert_not CampfireLine.find(json.dig("message", "id")).also_in_channel
  end
end
