require "test_helper"

# v2, la Messagerie en React : les derniers gestes v1 d'un message direct.
# Ce que ce banc gèle, avec les règles de la v1 (`PingsController`) :
# - archiver retire la conversation pour tout le monde, sans retour : elle
#   quitte la colonne de chacun et ne s'ouvre plus (404) ;
# - l'image de couverture d'un groupe se pose par un `signed_id` de
#   `/direct_uploads` (le mien, de ce hub, une image), se change, se retire ;
#   une conversation à deux n'en a pas ; l'en-tête et la colonne la montrent ;
# - « Voir tous les fichiers » liste les fichiers de la conversation, réponses
#   de fil comprises, le plus récent d'abord ;
# - tout cela dans MES conversations de CE hub seulement (404 sinon) ;
# - les portes `/ouvrir/salon` et `/ouvrir/ping` n'existent plus.
class ApiMyMessagingArchivesTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @third_party = User.create!(email_address: "tiers-archives@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: @third_party, hub: @hub, role: "member")
    @group = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one, @third_party ])
    @for_two = PingConversation.one_on_one(hub: @hub, users: [ @me, @other_one ])
    sign_in_as @me
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def ecrire(verb, path, **params) = send(verb, path, params:, headers: ORIGIN, as: :json)

  def envoi(name = "couverture.png", bytes = "png", type: "image/png", user: @me, hub: @hub)
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: name, byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: type)
    blob.upload(StringIO.new(bytes))
    blob.signed_id
  end

  test "archiver : la conversation disparaît pour tout le monde et ne s'ouvre plus" do
    ecrire(:post, "/api/v1/pings/#{@group.id}/archive")
    assert_response :success
    assert json.dig("ping", "archived")

    get "/api/v1/my/messaging"
    assert_not_includes json.dig("messagerie", "directs").map { _1["id"] }, @group.id
    get "/api/v1/my/messaging/pings/#{@group.id}"
    assert_response :not_found

    sign_in_as @other_one
    post switch_hub_path(@hub)
    get "/api/v1/my/messaging/pings/#{@group.id}"
    assert_response :not_found, "archivée pour tout le monde"
    ecrire(:post, "/api/v1/pings/#{@group.id}/archive")
    assert_response :not_found, "et sans retour : on n'archive pas deux fois"
  end

  test "archiver : seulement une de mes conversations" do
    other = PingConversation.one_on_one(hub: @hub, users: [ @other_one, @third_party ])
    ecrire(:post, "/api/v1/pings/#{other.id}/archive")
    assert_response :not_found
    assert_nil other.reload.archived_at
  end

  test "la couverture d'un groupe : poser, montrer, changer, retirer" do
    ecrire(:patch, "/api/v1/pings/#{@group.id}/cover", cover: envoi)
    assert_response :success
    assert json.dig("ping", "cover")
    first = @group.reload.cover.blob

    get "/api/v1/my/messaging/pings/#{@group.id}"
    assert_match %r{\A/rails/active_storage/representations/}, json.dig("conversation", "couverture")
    get "/api/v1/my/messaging"
    row = json.dig("messagerie", "directs").find { _1["id"] == @group.id }
    assert row["couverture"].present?
    assert_nil json.dig("messagerie", "directs").find { _1["id"] == @for_two.id }["couverture"]

    ecrire(:patch, "/api/v1/pings/#{@group.id}/cover", cover: envoi("autre.jpg", "jpg", type: "image/jpeg"))
    assert_response :success
    assert_not_equal first.id, @group.reload.cover.blob.id

    ecrire(:delete, "/api/v1/pings/#{@group.id}/cover")
    assert_response :success
    assert_not json.dig("ping", "cover")
    assert_not @group.reload.cover.attached?
    get "/api/v1/my/messaging/pings/#{@group.id}"
    assert_nil json.dig("conversation", "couverture")
  end

  test "la couverture : refusée à deux, hors image, pour le fichier d'un autre ou d'un autre hub, et chez autrui" do
    ecrire(:patch, "/api/v1/pings/#{@for_two.id}/cover", cover: envoi)
    assert_response :unprocessable_content
    assert_equal "not_a_group", json.dig("error", "code")

    ecrire(:patch, "/api/v1/pings/#{@group.id}/cover", cover: envoi("plan.pdf", "%PDF", type: "application/pdf"))
    assert_equal "not_an_image", json.dig("error", "code")
    ecrire(:patch, "/api/v1/pings/#{@group.id}/cover", cover: envoi("dessin.svg", "<svg/>", type: "image/svg+xml"))
    assert_equal "not_an_image", json.dig("error", "code")

    ecrire(:patch, "/api/v1/pings/#{@group.id}/cover", cover: envoi(user: @other_one))
    assert_equal "invalid_signed_id", json.dig("error", "code")
    ecrire(:patch, "/api/v1/pings/#{@group.id}/cover", cover: envoi(hub: hubs(:catalunya)))
    assert_equal "invalid_signed_id", json.dig("error", "code")
    assert_not @group.reload.cover.attached?

    four = User.create!(email_address: "quatre-archives@exemple.org", password: "motdepasse-123", first_name: "Quatre", last_name: "Exemple")
    Membership.create!(user: four, hub: @hub, role: "member")
    other = PingConversation.one_on_one(hub: @hub, users: [ @other_one, @third_party, four ])
    ecrire(:patch, "/api/v1/pings/#{other.id}/cover", cover: envoi)
    assert_response :not_found
    ecrire(:delete, "/api/v1/pings/#{other.id}/cover")
    assert_response :not_found
  end

  test "isolation des hubs : ma conversation d'un autre hub ne se gère ni ne se liste depuis celui-ci" do
    elsewhere = hubs(:catalunya)
    [ @me, @other_one, @third_party ].each { |u| Membership.find_or_create_by!(user: u, hub: elsewhere) { |m| m.role = "member" } }
    distant = PingConversation.one_on_one(hub: elsewhere, users: [ @me, @other_one, @third_party ])
    ecrire(:patch, "/api/v1/pings/#{distant.id}/cover", cover: envoi)
    assert_response :not_found
    ecrire(:post, "/api/v1/pings/#{distant.id}/archive")
    assert_response :not_found
    get "/api/v1/my/messaging/pings/#{distant.id}/files"
    assert_response :not_found
    assert_nil distant.reload.archived_at
  end

  test "voir tous les fichiers : ceux de la conversation, fils compris, le plus récent d'abord ; 404 ailleurs" do
    root = nil
    Current.set(user: @other_one, hub: @hub) do
      root = @for_two.ping_messages.create!(creator: @other_one, body: "Le plan")
      root.files.attach(io: StringIO.new("%PDF"), filename: "plan.pdf", content_type: "application/pdf")
    end
    travel 1.minute
    answer = Current.set(user: @me, hub: @hub) do
      m = @for_two.ping_messages.create!(creator: @me, body: "La photo", thread_parent: root, also_in_channel: false)
      m.files.attach(io: StringIO.new("jpg"), filename: "photo.jpg", content_type: "image/jpeg")
      m
    end
    Current.set(user: @other_one, hub: @hub) do
      @group.ping_messages.create!(creator: @other_one, body: "Ailleurs").files.attach(io: StringIO.new("x"), filename: "ailleurs.txt", content_type: "text/plain")
    end

    get "/api/v1/my/messaging/pings/#{@for_two.id}/files"
    assert_response :success
    assert_equal %w[photo.jpg plan.pdf], json["fichiers"].map { _1["nom"] }
    photo = json["fichiers"].first
    assert_equal "image", photo["genre"]
    assert_equal answer.id, photo["message_id"]
    assert_equal root.id, photo["fil_racine_id"]
    assert_equal false, photo["dans_le_flux"]
    assert_equal @me.id, photo.dig("auteur", "id")
    assert_match %r{disposition=attachment}, photo["telechargement"]
    assert_equal @for_two.id, json.dig("conversation", "id")

    other = PingConversation.one_on_one(hub: @hub, users: [ @other_one, @third_party ])
    get "/api/v1/my/messaging/pings/#{other.id}/files"
    assert_response :not_found
  end

  test "les portes /ouvrir/salon et /ouvrir/ping sont retirées ; l'en-tête ne porte plus de lien v1" do
    get "/open/ping/#{@for_two.id}"
    assert_response :not_found
    get "/open/salon/1"
    assert_response :not_found
    get "/api/v1/my/messaging/pings/#{@for_two.id}"
    assert_not json["conversation"].key?("v1")
  end
end
