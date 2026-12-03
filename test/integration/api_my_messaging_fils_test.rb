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
class ApiMyMessagingFilsTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update_column(:role, "member")
    @autre.update!(first_name: "Julie", last_name: "Exemple")
    @dehors = User.create!(email_address: "dehors-fils@exemple.org", password: "motdepasse-123", first_name: "Hors", last_name: "Projet")
    Membership.create!(user: @dehors, hub: @hub, role: "member")
    @projet = nouveau_projet("Verger", [ @autre, @moi ])
    @salon = salon_de(@projet)
    @racine = Current.set(user: @autre, hub: @hub) { @salon.recordable.lines.create!(creator: @autre, body: "On plante samedi ?") }
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def nouveau_projet(nom, membres)
    Current.set(user: membres.first, hub: @hub) do
      p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: membres.first, access: "invite_only")
      membres.each { |u| p.project_memberships.create!(user: u) }
      p
    end
  end

  def salon_de(projet)
    Current.set(user: projet.creator, hub: @hub) { projet.install_tool!(kind: "campfire", name: "Chat", creator: projet.creator).root_recording }
  end

  def json = JSON.parse(response.body)
  def repondre(**params) = post("/api/v1/my/messaging/channels/#{@salon.id}/messages", params:, headers: ORIGINE, as: :json)

  test "répondre dans le fil : aussi dans le canal par défaut, l'auteur de la racine est notifié" do
    assert_difference -> { Notification.where(recipient: @autre).count }, 1 do
      repondre(rich_body: "<p>Oui, à 9 h</p>", thread_parent_id: @racine.id)
    end
    assert_response :created
    reponse = CampfireLine.find(json.dig("message", "id"))
    assert_equal @racine.id, reponse.thread_parent_id
    assert reponse.also_in_channel
    assert_equal @racine.id, json.dig("message", "fil_racine_id")

    repondre(rich_body: "<p>Seulement dans le fil</p>", thread_parent_id: @racine.id, also_in_channel: false)
    assert_not CampfireLine.find(json.dig("message", "id")).also_in_channel

    get "/api/v1/my/messaging/channels/#{@salon.id}"
    flux = json["messages"].map { _1["corps"] }
    assert_includes flux, "Oui, à 9 h"
    assert_not_includes flux, "Seulement dans le fil"
    racine = json["messages"].find { _1["id"] == @racine.id }
    assert_equal 2, racine["reponses"]
    assert_equal [ "Léa Martin" ].size, racine["derniers_repondants"].size
    assert racine["derniere_reponse_at"]
  end

  test "une réponse à une réponse se rattache à la racine ; une racine d'ailleurs est un 404" do
    repondre(rich_body: "<p>Première</p>", thread_parent_id: @racine.id)
    premiere = json.dig("message", "id")
    repondre(rich_body: "<p>Seconde</p>", thread_parent_id: premiere)
    assert_equal @racine.id, CampfireLine.find(json.dig("message", "id")).thread_parent_id

    ailleurs = salon_de(nouveau_projet("Ailleurs", [ @moi ]))
    etrangere = Current.set(user: @moi, hub: @hub) { ailleurs.recordable.lines.create!(creator: @moi, body: "Ailleurs") }
    assert_no_difference -> { CampfireLine.count } do
      repondre(rich_body: "<p>Fuite</p>", thread_parent_id: etrangere.id)
    end
    assert_response :not_found

    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { rich_body: "<p>x</p>", thread_parent_id: @racine.id }, headers: ORIGINE, as: :json
    assert_response :not_found
  end

  test "le panneau du fil : racine, réponses, suivi ; une réponse ouvre le fil de sa racine" do
    repondre(rich_body: "<p>Oui</p>", thread_parent_id: @racine.id)
    reponse = json.dig("message", "id")
    get "/api/v1/my/messaging/channels/#{@salon.id}/threads/#{reponse}"
    assert_response :success
    assert_equal @racine.id, json.dig("racine", "id")
    assert_equal [ "Oui" ], json["reponses"].map { _1["corps"] }
    assert json["suivi"]
    assert json["concerne"]
    assert_equal "canal", json.dig("conversation", "lieu")

    post "/api/v1/thread_unfollows", params: { kind: "campfire", id: @salon.id, message_id: @racine.id }, headers: ORIGINE, as: :json
    assert_response :created
    get "/api/v1/my/messaging/channels/#{@salon.id}/threads/#{@racine.id}"
    assert_not json["suivi"]
    assert json["concerne"]
  end

  # Pas de projet secret (#1170) : un salon se lit sans en être membre. Ce qui
  # ne se lit plus, c'est un salon à la corbeille (ou d'un outil éteint).
  test "un fil d'un salon que je ne vois pas, le ping d'autrui, un autre hub : 404" do
    compta = salon_de(nouveau_projet("Compta", [ @autre ]))
    secret = Current.set(user: @autre, hub: @hub) { compta.recordable.lines.create!(creator: @autre, body: "Secret") }
    compta.update_columns(status: "trashed")
    get "/api/v1/my/messaging/channels/#{compta.id}/threads/#{secret.id}"
    assert_response :not_found
    post "/api/v1/my/messaging/channels/#{compta.id}/threads/#{secret.id}/read", headers: ORIGINE
    assert_response :not_found
    get "/api/v1/my/messaging/channels/#{@salon.id}/threads/#{secret.id}"
    assert_response :not_found

    leur = PingConversation.one_on_one(hub: @hub, users: [ @autre, @dehors ])
    mot = leur.ping_messages.create!(creator: @autre, body: "Entre nous")
    get "/api/v1/my/messaging/pings/#{leur.id}/threads/#{mot.id}"
    assert_response :not_found

    ailleurs = hubs(:catalunya)
    Membership.find_or_create_by!(user: @moi, hub: ailleurs) { |m| m.role = "member" }
    get "/api/v1/my/messaging/channels/#{@salon.id}/threads/#{@racine.id}", headers: { "X-Hub-Id" => ailleurs.id.to_s }
    assert_response :not_found
  end

  test "un fil de ping : répondre, lire, et la vue Fils compte ses non-lus" do
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    racine = conv.ping_messages.create!(creator: @moi, body: "Tu viens ?")
    Current.set(user: @autre, hub: @hub) { conv.ping_messages.create!(creator: @autre, body: "Oui", thread_parent: racine, also_in_channel: false) }

    get "/api/v1/my/messaging/threads"
    assert_response :success
    fil = json["fils"].find { _1["racine_id"] == racine.id }
    assert_equal "direct", fil["lieu"]
    assert_equal conv.id, fil["conversation_id"]
    assert_equal 1, fil["non_lus"]

    post "/api/v1/my/messaging/pings/#{conv.id}/threads/#{racine.id}/read", headers: ORIGINE
    assert_response :no_content
    get "/api/v1/my/messaging/threads"
    assert_equal 0, json["fils"].find { _1["racine_id"] == racine.id }["non_lus"]

    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { rich_body: "<p>Super</p>", thread_parent_id: racine.id, also_in_channel: false }, headers: ORIGINE, as: :json
    assert_response :created
    get "/api/v1/my/messaging/pings/#{conv.id}/threads/#{racine.id}"
    assert_equal %w[Oui Super], json["reponses"].map { _1["corps"] }
  end

  test "gardé de côté : le repère sur le message, et la liste ne montre pas un salon devenu inaccessible" do
    post "/api/v1/my/saved_messages", params: { kind: "campfire", message_id: @racine.id }, headers: ORIGINE, as: :json
    assert_response :created
    garde = json.dig("saved_message", "id")
    assert_equal "Verger", json.dig("saved_message", "channel_name")

    get "/api/v1/my/messaging/channels/#{@salon.id}"
    assert_equal garde, json["messages"].find { _1["id"] == @racine.id }["garde_id"]
    get "/api/v1/my/messaging"
    assert_equal 1, json.dig("messagerie", "gardes_a_traiter")

    get "/api/v1/my/saved_messages"
    assert_equal [ garde ], json["saved_messages"].map { _1["id"] }

    @salon.update_columns(status: "trashed")
    get "/api/v1/my/saved_messages"
    assert_empty json["saved_messages"]
    get "/api/v1/my/saved_messages/#{garde}"
    assert_response :not_found
  end

  test "une réponse gardée qui est restée dans le fil donne sa racine" do
    repondre(rich_body: "<p>Dans le fil</p>", thread_parent_id: @racine.id, also_in_channel: false)
    post "/api/v1/my/saved_messages", params: { kind: "campfire", message_id: json.dig("message", "id") }, headers: ORIGINE, as: :json
    assert_equal @racine.id, json.dig("saved_message", "thread_root_id")
  end

  test "une marque devenue illisible ne se traite ni ne devient tâche (salon supprimé, conversation quittée) ; elle se retire" do
    post "/api/v1/my/saved_messages", params: { kind: "campfire", message_id: @racine.id }, headers: ORIGINE, as: :json
    du_salon = json.dig("saved_message", "id")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    message = Current.set(user: @autre, hub: @hub) { conv.ping_messages.create!(creator: @autre, body: "Secret du direct") }
    post "/api/v1/my/saved_messages", params: { kind: "ping", message_id: message.id }, headers: ORIGINE, as: :json
    du_direct = json.dig("saved_message", "id")

    @salon.update_columns(status: "trashed")
    conv.remove_participant!(@moi)

    [ du_salon, du_direct ].each do |garde|
      patch "/api/v1/my/saved_messages/#{garde}", params: { saved_message: { completed: true } }, headers: ORIGINE, as: :json
      assert_response :not_found
      assert_not_includes response.body, "Secret"
      post "/api/v1/my/saved_messages/#{garde}/task", headers: ORIGINE, as: :json
      assert_response :not_found
      assert_nil SavedMessage.find(garde).completed_at
    end
    assert_no_difference -> { PersonalReminder.count } do
      post "/api/v1/my/saved_messages/#{du_direct}/task", headers: ORIGINE, as: :json
    end

    delete "/api/v1/my/saved_messages/#{du_direct}", headers: ORIGINE
    assert_response :no_content
  end

  test "la liste mêle salons et directs, préchargés ; les repères ne valent que dans ce hub" do
    post "/api/v1/my/saved_messages", params: { kind: "campfire", message_id: @racine.id }, headers: ORIGINE, as: :json
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    message = conv.ping_messages.create!(creator: @autre, body: "Le devis")
    post "/api/v1/my/saved_messages", params: { kind: "ping", message_id: message.id }, headers: ORIGINE, as: :json
    get "/api/v1/my/saved_messages"
    assert_response :success
    assert_equal %w[campfire ping].sort, json["saved_messages"].map { _1["kind"] }.sort

    SavedMessage.where(user: @moi).update_all(hub_id: Hub.where.not(id: @hub.id).first!.id)
    get "/api/v1/my/messaging/channels/#{@salon.id}"
    assert_nil json["messages"].find { _1["id"] == @racine.id }["garde_id"]
  end

  test "also_in_channel « 0 » vaut non, comme le formulaire v1" do
    repondre(rich_body: "<p>Rien que le fil</p>", thread_parent_id: @racine.id, also_in_channel: "0")
    assert_response :created
    assert_not CampfireLine.find(json.dig("message", "id")).also_in_channel
  end
end
