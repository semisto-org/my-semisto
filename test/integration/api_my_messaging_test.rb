require "test_helper"

# v2, la Messagerie en React (GET/POST /api/v1/my/messaging…). Ce que ce banc gèle :
# - la colonne est celle de la v1 (`Messagerie`) : non lus en tête, favoris,
#   dossiers, messages directs ; un projet dont je ne suis pas membre n'y est pas ;
# - ouvrir un salon ou un ping ne marque rien ; `read` le fait, et le trait
#   « Nouveaux messages » se lit avant ;
# - les 30 derniers messages, puis l'historique par `before` ;
# - écrire : le message part, le canal est lu ; un salon de projet archivé
#   refuse (`read_only_project`), un ping d'autrui ou d'un autre hub est un 404 ;
# - les réponses restées dans leur fil ne sont pas dans le flux ;
# - sans même origine, l'écriture est refusée ; sans session, 401.
class ApiMyMessagingTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    memberships(:one_wallonie).update_column(:role, "member")
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def projet(nom, membre: true, favori: false, dossier: nil)
    Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @autre, folder: dossier, access: "invite_only")
      p.project_memberships.create!(user: @autre)
      p.project_memberships.create!(user: @moi, starred: favori) if membre
      p
    end
  end

  def salon(p)
    Current.set(user: @autre, hub: @hub) do
      p.tools.find_by(kind: "campfire")&.root_recording || p.install_tool!(kind: "campfire", name: "Chat", creator: @autre).root_recording
    end
  end

  def dire(recording, texte, auteur: @autre, il_y_a: 0)
    Current.set(user: auteur, hub: @hub) do
      l = recording.recordable.lines.create!(creator: auteur, body: texte)
      l.update_columns(created_at: il_y_a.minutes.ago) if il_y_a.positive?
      l
    end
  end

  def json = JSON.parse(response.body)

  test "la colonne : non lus en tête, favoris, dossiers, messages directs ; pas les projets des autres" do
    dossier = Folder.create!(hub: @hub, name: "Projets clients")
    verger = salon(projet("Verger", dossier: dossier))
    salon(projet("Jardin", favori: true))
    salon(projet("Projet des autres", membre: false))
    calme = salon(projet("Compta"))
    CampfireRead.touch_read(user: @moi, campfire: calme.recordable)
    dire(verger, "Qui vient samedi ?")
    PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])

    get "/api/v1/my/messaging"
    assert_response :success
    m = json["messagerie"]
    assert_equal @hub.id, m.dig("hub", "id")
    assert_equal [ verger.id ], m["non_lus"].map { _1["id"] }
    assert_equal 1, m["non_lus"].first["non_lus"]
    assert_equal [ "Jardin" ], m["favoris"].map { _1["nom"] }
    noms = m["sections"].flat_map { |s| s["canaux"].map { _1["nom"] } }
    assert_includes noms, "Compta"
    assert_not_includes noms, "Verger", "une ligne non lue n'est pas répétée à sa place"
    assert_not_includes (noms + m["favoris"].map { _1["nom"] }), "Projet des autres"
    assert_equal [ @autre.display_name ], m["directs"].map { _1["nom"] }
  end

  test "ouvrir un salon ne marque rien ; read le marque, et le trait se lit avant" do
    verger = salon(projet("Verger"))
    dire(verger, "Ancien", il_y_a: 10)
    CampfireRead.touch_read(user: @moi, campfire: verger.recordable, at: 5.minutes.ago)
    nouveau = dire(verger, "Nouveau")

    get "/api/v1/my/messaging/channels/#{verger.id}"
    assert_response :success
    assert_equal %w[Ancien Nouveau], json["messages"].map { _1["corps"] }
    assert_equal nouveau.id, json["frontiere_id"]
    assert_equal "Verger", json.dig("conversation", "nom")
    assert_not json.dig("conversation", "lecture_seule")
    assert_equal 1, Campfire.unread_line_counts_for(@moi, [ verger.recordable_id ])[verger.recordable_id].to_i

    post "/api/v1/my/messaging/channels/#{verger.id}/read", headers: ORIGINE
    assert_response :no_content
    assert_equal 0, Campfire.unread_line_counts_for(@moi, [ verger.recordable_id ])[verger.recordable_id].to_i
  end

  test "les 30 derniers, puis l'historique avec before" do
    verger = salon(projet("Verger"))
    CampfireRead.touch_read(user: @moi, campfire: verger.recordable, at: 1.day.from_now)
    lignes = 35.times.map { |i| dire(verger, "Ligne #{i}", il_y_a: 100 - i) }

    get "/api/v1/my/messaging/channels/#{verger.id}"
    assert_equal 30, json["messages"].size
    assert_equal "Ligne 34", json["messages"].last["corps"]
    assert json["plus_anciens"]
    premier = json["messages"].first["id"]
    assert_equal lignes[5].id, premier

    get "/api/v1/my/messaging/channels/#{verger.id}?before=#{premier}"
    assert_equal (0..4).map { "Ligne #{_1}" }, json["messages"].map { _1["corps"] }
    assert_not json["plus_anciens"]
  end

  test "une réponse restée dans son fil n'est pas dans le flux" do
    verger = salon(projet("Verger"))
    racine = dire(verger, "Racine")
    Current.set(user: @autre, hub: @hub) do
      verger.recordable.lines.create!(creator: @autre, body: "Dans le fil", thread_parent: racine, also_in_channel: false)
    end

    get "/api/v1/my/messaging/channels/#{verger.id}"
    assert_equal [ "Racine" ], json["messages"].map { _1["corps"] }
    assert_equal 1, json["messages"].first["reponses"]
  end

  test "écrire dans un salon : le message part et le canal est lu" do
    verger = salon(projet("Verger"))
    dire(verger, "Bonjour")

    post "/api/v1/my/messaging/channels/#{verger.id}/messages", params: { body: "  On y sera.  " }, headers: ORIGINE, as: :json
    assert_response :created
    assert_equal "On y sera.", json.dig("message", "corps")
    assert json.dig("message", "mien")
    assert_equal "On y sera.", verger.recordable.lines.order(:id).last.body
    assert_equal 0, Campfire.unread_line_counts_for(@moi, [ verger.recordable_id ])[verger.recordable_id].to_i

    post "/api/v1/my/messaging/channels/#{verger.id}/messages", params: { body: "   " }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "body_required", json.dig("error", "code")
  end

  test "un salon de projet archivé se lit en lecture seule et refuse l'écriture" do
    p = projet("Verger")
    verger = salon(p)
    p.update_columns(status: "archived")

    get "/api/v1/my/messaging/channels/#{verger.id}"
    assert_response :success
    assert json.dig("conversation", "lecture_seule")
    assert json.dig("conversation", "archive")

    assert_no_difference -> { CampfireLine.count } do
      post "/api/v1/my/messaging/channels/#{verger.id}/messages", params: { body: "Coucou" }, headers: ORIGINE, as: :json
    end
    assert_response :forbidden
    assert_equal "read_only_project", json.dig("error", "code")
  end

  test "un salon d'un projet sur invitation dont je ne suis pas se lit en lecture seule, comme en v1" do
    etranger = salon(projet("Projet des autres", membre: false))
    get "/api/v1/my/messaging/channels/#{etranger.id}"
    assert_response :success
    assert json.dig("conversation", "lecture_seule")
    assert_no_difference -> { CampfireLine.count } do
      post "/api/v1/my/messaging/channels/#{etranger.id}/messages", params: { body: "Coucou" }, headers: ORIGINE, as: :json
    end
    assert_response :forbidden
    assert_equal "read_only_project", json.dig("error", "code")
  end

  test "un salon d'un autre hub, ou d'un outil éteint par le hub, est un 404" do
    verger = salon(projet("Verger"))
    @hub.update!(disabled_tools: [ "campfire" ])
    get "/api/v1/my/messaging/channels/#{verger.id}"
    assert_response :not_found
    @hub.update!(disabled_tools: [])

    ailleurs = hubs(:catalunya)
    Membership.find_or_create_by!(user: @moi, hub: ailleurs) { |m| m.role = "member" }
    get "/api/v1/my/messaging/channels/#{verger.id}", headers: { "X-Hub-Id" => ailleurs.id.to_s }
    assert_response :not_found
  end

  test "un message direct : lire, écrire, marquer lu ; celui des autres est un 404" do
    tiers = User.create!(email_address: "tiers@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    conv.ping_messages.create!(creator: @autre, body: "Tu as la clé ?")
    autre_conv = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])

    get "/api/v1/my/messaging/pings/#{conv.id}"
    assert_response :success
    assert_equal [ "Tu as la clé ?" ], json["messages"].map { _1["corps"] }
    assert_equal [ @autre.full_name ], json.dig("conversation", "participants").map { _1["name"] }
    assert conv.unread_for?(@moi)

    post "/api/v1/my/messaging/pings/#{conv.id}/messages", params: { body: "Oui" }, headers: ORIGINE, as: :json
    assert_response :created
    assert_not conv.reload.unread_for?(@moi)

    post "/api/v1/my/messaging/pings/#{conv.id}/read", headers: ORIGINE
    assert_response :no_content

    get "/api/v1/my/messaging/pings/#{autre_conv.id}"
    assert_response :not_found
    post "/api/v1/my/messaging/pings/#{autre_conv.id}/messages", params: { body: "Intrus" }, headers: ORIGINE, as: :json
    assert_response :not_found
  end

  test "écrire sans la même origine est refusé ; sans session, 401" do
    verger = salon(projet("Verger"))
    post "/api/v1/my/messaging/channels/#{verger.id}/messages", params: { body: "Coucou" }, as: :json
    assert_response :forbidden
    assert_equal "cross_origin", json.dig("error", "code")

    delete session_path
    get "/api/v1/my/messaging"
    assert_response :unauthorized
  end

  test "écrire « @Prénom » crée la mention et la notification, et la ligne est diffusée au salon" do
    @autre.update!(full_name: "Julie Exemple")
    verger = salon(projet("Verger"))
    flux = Turbo::StreamsChannel.send(:stream_name_from, verger.recordable)
    diffusions = capture_broadcasts(flux) do
      assert_difference -> { Notification.where(recipient: @autre, kind: "mention").count }, 1 do
        post "/api/v1/my/messaging/channels/#{verger.id}/messages", params: { body: "@Julie tu as les tuteurs ?" }, headers: ORIGINE, as: :json
      end
    end
    assert diffusions.any? { |d| d.to_s.include?("tu as les tuteurs") }, "la ligne arrive en direct chez les lecteurs v1"
    assert_response :created
    assert_equal [ @autre.id ], CampfireLine.find(json.dig("message", "id")).mentions.pluck(:mentioned_user_id)
  end

  test "sondes : hub étranger 422, salon à la corbeille 404, before d'un autre canal 404, read du ping d'autrui 404" do
    verger = salon(projet("Verger"))
    autre_salon = salon(projet("Compta"))
    ligne_ailleurs = dire(autre_salon, "Ailleurs")

    memberships(:one_catalunya).delete
    get "/api/v1/my/messaging", headers: { "X-Hub-Id" => hubs(:catalunya).id.to_s }
    assert_response :unprocessable_content
    assert_equal "hub_required", json.dig("error", "code")

    get "/api/v1/my/messaging/channels/#{verger.id}?before=#{ligne_ailleurs.id}"
    assert_response :not_found

    tiers = User.create!(email_address: "tiers2@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: tiers, hub: @hub, role: "member")
    autre_conv = PingConversation.one_on_one(hub: @hub, users: [ @autre, tiers ])
    post "/api/v1/my/messaging/pings/#{autre_conv.id}/read", headers: ORIGINE
    assert_response :not_found

    verger.update_columns(status: "trashed")
    get "/api/v1/my/messaging/channels/#{verger.id}"
    assert_response :not_found
    post "/api/v1/my/messaging/channels/#{verger.id}/read", headers: ORIGINE
    assert_response :not_found
  end

  test "une réponse de fil envoyée aussi dans le canal y garde sa racine ; plus de lien vers la v1" do
    verger = salon(projet("Verger"))
    racine = dire(verger, "Racine")
    Current.set(user: @autre, hub: @hub) do
      verger.recordable.lines.create!(creator: @autre, body: "Aussi dans le canal", thread_parent: racine, also_in_channel: true)
    end
    get "/api/v1/my/messaging/channels/#{verger.id}"
    assert_not json["conversation"].key?("v1")
    assert_equal racine.id, json["messages"].last["fil_racine_id"]
  end
end
