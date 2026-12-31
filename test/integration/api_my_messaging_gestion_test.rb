require "test_helper"

# v2, la Messagerie en React : GÉRER SES MESSAGES DIRECTS, la sourdine, la
# présence. Ce que ce banc gèle, avec les règles de la v1 :
# - on n'écrit qu'aux personnes de `User.pingable_by` (un membre : celles de
#   ses projets, les admins, Nova ; un admin : tout le hub), jamais à quelqu'un
#   d'un autre hub ;
# - ouvrir un message direct rouvre la conversation qui réunit déjà
#   exactement ces personnes ;
# - renommer, ajouter, quitter : seulement dans MES conversations de CE hub ;
#   une conversation quittée répond 404 ;
# - la sourdine se pose sur ce qu'on peut lire, et la colonne la montre ;
# - la présence ne dit rien de quelqu'un hors du hub.
class ApiMyMessagingGestionTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:two) # membre (pas admin) de Wallonie
    @proche = users(:one)
    @proche.update_columns(first_name: "Proche", last_name: "Exemple")
    memberships(:one_wallonie).update_column(:role, "member")
    @inconnu = personne("inconnu")
    @projet = Current.set(user: @proche, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @proche, access: "invite_only")
      [ @proche, @moi ].each { |u| p.project_memberships.create!(user: u) }
      p
    end
    @salon = Current.set(user: @proche, hub: @hub) { @projet.install_tool!(kind: "campfire", name: "Chat", creator: @proche).root_recording }
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)

  def personne(name, hub: @hub)
    u = User.create!(email_address: "#{name}-gestion@exemple.org", password: "motdepasse-123", first_name: name.capitalize, last_name: "Exemple")
    Membership.create!(user: u, hub: hub, role: "member")
    u
  end

  def ecrire(verb, path, **params) = send(verb, path, params:, headers: ORIGINE, as: :json)

  test "les personnes à qui écrire : celles de mes projets, pas un inconnu du hub ni quelqu'un d'un autre hub" do
    elsewhere = personne("lointain", hub: hubs(:catalunya))
    @proche.update_column(:last_seen_at, 1.minute.ago)
    get "/api/v1/my/messaging/people"
    assert_response :success
    ids = json["personnes"].map { _1["id"] }
    assert_includes ids, @proche.id
    assert_not_includes ids, @inconnu.id
    assert_not_includes ids, elsewhere.id
    assert_not_includes ids, @moi.id
    assert json["personnes"].find { _1["id"] == @proche.id }["en_ligne"]

    get "/api/v1/my/messaging/people", params: { q: @proche.first_name.downcase }
    assert_equal [ @proche.id ], json["personnes"].map { _1["id"] } - [ User.nova.id ]
  end

  test "la recherche de personnes se fait au serveur, accents et casse ignorés, et ne sort pas de ce que je peux voir" do
    @proche.update_columns(first_name: "Élodie")
    get "/api/v1/my/messaging/people", params: { q: "ELODIE" }
    assert_equal [ @proche.id ], json["personnes"].map { _1["id"] }
    get "/api/v1/my/messaging/people", params: { q: "inconnu" }
    assert_empty json["personnes"], "le filtre ne rouvre pas la porte à quelqu'un hors de mes projets"
    get "/api/v1/my/messaging/people", params: { q: "%" }
    assert_empty json["personnes"], "un % se cherche tel quel"
  end

  test "ouvrir un message direct : la conversation existante se rouvre ; personne de non pingable, 403 ; personne, 422" do
    ecrire(:post, "/api/v1/my/messaging/pings", user_ids: [ @proche.id ])
    assert_response :created
    id = json.dig("conversation", "id")
    ecrire(:post, "/api/v1/my/messaging/pings", user_ids: [ @proche.id, @moi.id ])
    assert_equal id, json.dig("conversation", "id")

    ecrire(:post, "/api/v1/my/messaging/pings", user_ids: [ @proche.id, @inconnu.id ])
    assert_response :forbidden
    assert_equal "users_not_pingable", json.dig("error", "code")
    ecrire(:post, "/api/v1/my/messaging/pings", user_ids: [ personne("catalan", hub: hubs(:catalunya)).id ])
    assert_response :forbidden
    ecrire(:post, "/api/v1/my/messaging/pings", user_ids: [])
    assert_response :unprocessable_content
    assert_equal "pick_someone", json.dig("error", "code")

    other = personne("autre")
    @projet.project_memberships.create!(user: other)
    ecrire(:post, "/api/v1/my/messaging/pings", user_ids: [ @proche.id, other.id ], name: "Équipe verger")
    assert_response :created
    get "/api/v1/my/messaging/pings/#{json.dig("conversation", "id")}"
    assert_equal "Équipe verger", json.dig("conversation", "nom")
    assert json.dig("conversation", "groupe")
  end

  test "renommer, ajouter, quitter : seulement dans mes conversations ; quittée, elle répond 404" do
    at_me = PingConversation.one_on_one(hub: @hub, users: [ @moi, @proche ])
    not_mine = PingConversation.one_on_one(hub: @hub, users: [ @proche, @inconnu ])

    ecrire(:patch, "/api/v1/pings/#{not_mine.id}/name", name: "Volé")
    assert_response :not_found
    ecrire(:post, "/api/v1/pings/#{not_mine.id}/members", user_id: @proche.id)
    assert_response :not_found
    assert_equal [ @proche, @inconnu ].map(&:id).sort, not_mine.participants.map(&:id).sort

    ecrire(:post, "/api/v1/pings/#{at_me.id}/members", user_id: @inconnu.id)
    assert_response :forbidden
    other = personne("autre")
    @projet.project_memberships.create!(user: other)
    ecrire(:post, "/api/v1/pings/#{at_me.id}/members", user_id: other.id)
    assert_response :success
    ecrire(:patch, "/api/v1/pings/#{at_me.id}/name", name: "Trio")
    get "/api/v1/my/messaging/pings/#{at_me.id}"
    assert_equal "Trio", json.dig("conversation", "nom")
    assert_equal [ @proche.id, other.id ].sort, json.dig("conversation", "participants").map { _1["id"] }.sort

    ecrire(:delete, "/api/v1/pings/#{at_me.id}/membership")
    assert_response :no_content
    get "/api/v1/my/messaging/pings/#{at_me.id}"
    assert_response :not_found
    ecrire(:post, "/api/v1/my/messaging/pings/#{at_me.id}/messages", rich_body: "<p>Encore là ?</p>")
    assert_response :not_found
    get "/api/v1/my/messaging"
    assert_not_includes json.dig("messagerie", "directs").map { _1["id"] }, at_me.id
  end

  test "ajouter quelqu'un sans le nommer est refusé, et personne n'entre dans la conversation" do
    at_me = PingConversation.one_on_one(hub: @hub, users: [ @moi, @proche ])
    assert_no_difference -> { at_me.reload.participants.count } do
      ecrire(:post, "/api/v1/pings/#{at_me.id}/members", user_id: "")
    end
    assert_includes [ 400, 403, 404, 422 ], response.status
  end

  test "isolation des hubs : ma conversation d'un autre hub ne s'ouvre ni ne se gère depuis celui-ci" do
    catalunya = hubs(:catalunya)
    Membership.create!(user: @moi, hub: catalunya, role: "member")
    elsewhere = PingConversation.one_on_one(hub: catalunya, users: [ @moi, personne("catalan", hub: catalunya) ])
    get "/api/v1/my/messaging/pings/#{elsewhere.id}"
    assert_response :not_found
    ecrire(:post, "/api/v1/my/messaging/pings/#{elsewhere.id}/mute")
    assert_response :not_found
    ecrire(:patch, "/api/v1/pings/#{elsewhere.id}/name", name: "Ici")
    assert_response :not_found
    assert_nil elsewhere.reload.name
  end

  test "les favoris : un canal ou un message direct monte dans « Favoris » et quitte sa place ; 404 ailleurs" do
    direct = PingConversation.one_on_one(hub: @hub, users: [ @moi, @proche ])
    ecrire(:post, "/api/v1/my/messaging/channels/#{@salon.id}/favorite")
    assert_response :no_content
    ecrire(:post, "/api/v1/my/messaging/pings/#{direct.id}/favorite")
    assert_response :no_content
    ecrire(:post, "/api/v1/my/messaging/pings/#{direct.id}/favorite") # deux fois : rien de plus
    assert_response :no_content
    assert_equal 2, ChannelFavorite.where(user: @moi).count

    get "/api/v1/my/messaging"
    m = json["messagerie"]
    assert_equal [ [ "canal", @salon.id ], [ "direct", direct.id ] ], m["favoris"].map { [ _1["lieu"], _1["id"] ] }
    assert m["favoris"].all? { _1["favori"] }
    assert_not_includes m["sections"].flat_map { _1["canaux"] }.map { _1["id"] }, @salon.id
    assert_not_includes m["directs"].map { _1["id"] }, direct.id
    get "/api/v1/my/messaging/channels/#{@salon.id}"
    assert json.dig("conversation", "favori")
    get "/api/v1/my/messaging/pings/#{direct.id}"
    assert json.dig("conversation", "favori")

    # Un nouveau message le fait monter dans « Non lus », comme toute ligne.
    Current.set(user: @proche, hub: @hub) { @salon.recordable.lines.create!(creator: @proche, body: "Coucou") }
    get "/api/v1/my/messaging"
    assert_equal [ @salon.id ], json.dig("messagerie", "non_lus").map { _1["id"] }
    assert_equal [ direct.id ], json.dig("messagerie", "favoris").map { _1["id"] }

    ecrire(:delete, "/api/v1/my/messaging/channels/#{@salon.id}/favorite")
    ecrire(:delete, "/api/v1/my/messaging/pings/#{direct.id}/favorite")
    assert_response :no_content
    get "/api/v1/my/messaging"
    assert_empty json.dig("messagerie", "favoris")
    assert_includes json.dig("messagerie", "directs").map { _1["id"] }, direct.id

    # Ce que je ne lis pas ne se met pas en favori.
    not_mine = PingConversation.one_on_one(hub: @hub, users: [ @proche, @inconnu ])
    ecrire(:post, "/api/v1/my/messaging/pings/#{not_mine.id}/favorite")
    assert_response :not_found
    catalunya = hubs(:catalunya)
    elsewhere = Current.set(user: @proche, hub: catalunya) do
      p = Project.create!(hub: catalunya, name: "Lointain", kind: "circle", creator: @proche, access: "all_access")
      p.project_memberships.create!(user: @proche)
      p.install_tool!(kind: "campfire", name: "Chat", creator: @proche).root_recording
    end
    ecrire(:post, "/api/v1/my/messaging/channels/#{elsewhere.id}/favorite")
    assert_response :not_found
    assert_equal 0, ChannelFavorite.where(user: @moi).count
  end

  test "la sourdine : sur ce que je lis, montrée dans la colonne et l'en-tête ; 404 ailleurs" do
    ecrire(:post, "/api/v1/my/messaging/channels/#{@salon.id}/mute")
    assert_response :no_content
    get "/api/v1/my/messaging/channels/#{@salon.id}"
    assert json.dig("conversation", "sourdine")
    get "/api/v1/my/messaging"
    assert json.dig("messagerie", "sections").flat_map { _1["canaux"] }.find { _1["id"] == @salon.id }["sourdine"]
    ecrire(:delete, "/api/v1/my/messaging/channels/#{@salon.id}/mute")
    get "/api/v1/my/messaging/channels/#{@salon.id}"
    assert_not json.dig("conversation", "sourdine")

    # Un salon d'un autre hub, ou à la corbeille, ne se lit pas : pas de sourdine.
    catalunya = hubs(:catalunya)
    elsewhere = Current.set(user: @proche, hub: catalunya) do
      p = Project.create!(hub: catalunya, name: "Lointain", kind: "circle", creator: @proche, access: "all_access")
      p.project_memberships.create!(user: @proche)
      p.install_tool!(kind: "campfire", name: "Chat", creator: @proche).root_recording
    end
    ecrire(:post, "/api/v1/my/messaging/channels/#{elsewhere.id}/mute")
    assert_response :not_found
    trash = Current.set(user: @proche, hub: @hub) { @projet.install_tool!(kind: "campfire", name: "Ancien", creator: @proche).root_recording }
    trash.update_columns(status: "trashed")
    ecrire(:post, "/api/v1/my/messaging/channels/#{trash.id}/mute")
    assert_response :not_found
    not_mine = PingConversation.one_on_one(hub: @hub, users: [ @proche, @inconnu ])
    ecrire(:post, "/api/v1/my/messaging/pings/#{not_mine.id}/mute")
    assert_response :not_found
    assert_equal 0, ChannelMute.where(user: @moi).count
  end

  test "la présence : le battement me marque en ligne et ne dit rien de quelqu'un d'un autre hub" do
    elsewhere = personne("lointain", hub: hubs(:catalunya))
    [ @proche, elsewhere ].each { _1.update_column(:last_seen_at, 1.minute.ago) }
    @inconnu.update_column(:last_seen_at, 10.minutes.ago)
    ecrire(:post, "/api/v1/my/messaging/presence", ids: [ @proche.id, elsewhere.id, @inconnu.id ])
    assert_response :success
    assert_equal [ @proche.id ], json["en_ligne"]
    assert @moi.reload.en_ligne?

    conv = PingConversation.one_on_one(hub: @hub, users: [ @moi, @proche ])
    get "/api/v1/my/messaging"
    direct = json.dig("messagerie", "directs").find { _1["id"] == conv.id } || json.dig("messagerie", "non_lus").find { _1["id"] == conv.id }
    assert direct["participants"].first["en_ligne"]
  end

  test "une conversation archivée ne se renomme plus, ne s'agrandit plus" do
    archived = PingConversation.one_on_one(hub: @hub, users: [ @moi, @proche ])
    archived.archive!
    other = personne("autre")
    @projet.project_memberships.create!(user: other)
    ecrire(:patch, "/api/v1/pings/#{archived.id}/name", name: "Ressuscitée")
    assert_response :not_found
    ecrire(:post, "/api/v1/pings/#{archived.id}/members", user_id: other.id)
    assert_response :not_found
    assert_nil archived.reload.name
    assert_equal 2, archived.participants.count
  end
end
