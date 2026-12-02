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
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    @autre = users(:two)
    [ @moi, @autre ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    @tiers = User.create!(email_address: "tiers-archives@exemple.org", password: "motdepasse-123", first_name: "Tiers", last_name: "Exemple")
    Membership.create!(user: @tiers, hub: @hub, role: "member")
    @groupe = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre, @tiers ])
    @a_deux = PingConversation.one_on_one(hub: @hub, users: [ @moi, @autre ])
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def json = JSON.parse(response.body)
  def ecrire(verbe, chemin, **params) = send(verbe, chemin, params:, headers: ORIGINE, as: :json)

  def envoi(nom = "couverture.png", octets = "png", type: "image/png", user: @moi, hub: @hub)
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: nom, byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: type)
    blob.upload(StringIO.new(octets))
    blob.signed_id
  end

  test "archiver : la conversation disparaît pour tout le monde et ne s'ouvre plus" do
    ecrire(:post, "/api/v1/pings/#{@groupe.id}/archive")
    assert_response :success
    assert json.dig("ping", "archived")

    get "/api/v1/my/messaging"
    assert_not_includes json.dig("messagerie", "directs").map { _1["id"] }, @groupe.id
    get "/api/v1/my/messaging/pings/#{@groupe.id}"
    assert_response :not_found

    sign_in_as @autre
    post switch_hub_path(@hub)
    get "/api/v1/my/messaging/pings/#{@groupe.id}"
    assert_response :not_found, "archivée pour tout le monde"
    ecrire(:post, "/api/v1/pings/#{@groupe.id}/archive")
    assert_response :not_found, "et sans retour : on n'archive pas deux fois"
  end

  test "archiver : seulement une de mes conversations" do
    autre = PingConversation.one_on_one(hub: @hub, users: [ @autre, @tiers ])
    ecrire(:post, "/api/v1/pings/#{autre.id}/archive")
    assert_response :not_found
    assert_nil autre.reload.archived_at
  end

  test "la couverture d'un groupe : poser, montrer, changer, retirer" do
    ecrire(:patch, "/api/v1/pings/#{@groupe.id}/cover", cover: envoi)
    assert_response :success
    assert json.dig("ping", "cover")
    premiere = @groupe.reload.cover.blob

    get "/api/v1/my/messaging/pings/#{@groupe.id}"
    assert_match %r{\A/rails/active_storage/representations/}, json.dig("conversation", "couverture")
    get "/api/v1/my/messaging"
    ligne = json.dig("messagerie", "directs").find { _1["id"] == @groupe.id }
    assert ligne["couverture"].present?
    assert_nil json.dig("messagerie", "directs").find { _1["id"] == @a_deux.id }["couverture"]

    ecrire(:patch, "/api/v1/pings/#{@groupe.id}/cover", cover: envoi("autre.jpg", "jpg", type: "image/jpeg"))
    assert_response :success
    assert_not_equal premiere.id, @groupe.reload.cover.blob.id

    ecrire(:delete, "/api/v1/pings/#{@groupe.id}/cover")
    assert_response :success
    assert_not json.dig("ping", "cover")
    assert_not @groupe.reload.cover.attached?
    get "/api/v1/my/messaging/pings/#{@groupe.id}"
    assert_nil json.dig("conversation", "couverture")
  end

  test "la couverture : refusée à deux, hors image, pour le fichier d'un autre ou d'un autre hub, et chez autrui" do
    ecrire(:patch, "/api/v1/pings/#{@a_deux.id}/cover", cover: envoi)
    assert_response :unprocessable_content
    assert_equal "not_a_group", json.dig("error", "code")

    ecrire(:patch, "/api/v1/pings/#{@groupe.id}/cover", cover: envoi("plan.pdf", "%PDF", type: "application/pdf"))
    assert_equal "not_an_image", json.dig("error", "code")
    ecrire(:patch, "/api/v1/pings/#{@groupe.id}/cover", cover: envoi("dessin.svg", "<svg/>", type: "image/svg+xml"))
    assert_equal "not_an_image", json.dig("error", "code")

    ecrire(:patch, "/api/v1/pings/#{@groupe.id}/cover", cover: envoi(user: @autre))
    assert_equal "invalid_signed_id", json.dig("error", "code")
    ecrire(:patch, "/api/v1/pings/#{@groupe.id}/cover", cover: envoi(hub: hubs(:catalunya)))
    assert_equal "invalid_signed_id", json.dig("error", "code")
    assert_not @groupe.reload.cover.attached?

    quatre = User.create!(email_address: "quatre-archives@exemple.org", password: "motdepasse-123", first_name: "Quatre", last_name: "Exemple")
    Membership.create!(user: quatre, hub: @hub, role: "member")
    autre = PingConversation.one_on_one(hub: @hub, users: [ @autre, @tiers, quatre ])
    ecrire(:patch, "/api/v1/pings/#{autre.id}/cover", cover: envoi)
    assert_response :not_found
    ecrire(:delete, "/api/v1/pings/#{autre.id}/cover")
    assert_response :not_found
  end

  test "isolation des hubs : ma conversation d'un autre hub ne se gère ni ne se liste depuis celui-ci" do
    ailleurs = hubs(:catalunya)
    [ @moi, @autre, @tiers ].each { |u| Membership.find_or_create_by!(user: u, hub: ailleurs) { |m| m.role = "member" } }
    lointaine = PingConversation.one_on_one(hub: ailleurs, users: [ @moi, @autre, @tiers ])
    ecrire(:patch, "/api/v1/pings/#{lointaine.id}/cover", cover: envoi)
    assert_response :not_found
    ecrire(:post, "/api/v1/pings/#{lointaine.id}/archive")
    assert_response :not_found
    get "/api/v1/my/messaging/pings/#{lointaine.id}/files"
    assert_response :not_found
    assert_nil lointaine.reload.archived_at
  end

  test "voir tous les fichiers : ceux de la conversation, fils compris, le plus récent d'abord ; 404 ailleurs" do
    racine = nil
    Current.set(user: @autre, hub: @hub) do
      racine = @a_deux.ping_messages.create!(creator: @autre, body: "Le plan")
      racine.files.attach(io: StringIO.new("%PDF"), filename: "plan.pdf", content_type: "application/pdf")
    end
    travel 1.minute
    reponse = Current.set(user: @moi, hub: @hub) do
      m = @a_deux.ping_messages.create!(creator: @moi, body: "La photo", thread_parent: racine, also_in_channel: false)
      m.files.attach(io: StringIO.new("jpg"), filename: "photo.jpg", content_type: "image/jpeg")
      m
    end
    Current.set(user: @autre, hub: @hub) do
      @groupe.ping_messages.create!(creator: @autre, body: "Ailleurs").files.attach(io: StringIO.new("x"), filename: "ailleurs.txt", content_type: "text/plain")
    end

    get "/api/v1/my/messaging/pings/#{@a_deux.id}/files"
    assert_response :success
    assert_equal %w[photo.jpg plan.pdf], json["fichiers"].map { _1["nom"] }
    photo = json["fichiers"].first
    assert_equal "image", photo["genre"]
    assert_equal reponse.id, photo["message_id"]
    assert_equal racine.id, photo["fil_racine_id"]
    assert_equal false, photo["dans_le_flux"]
    assert_equal @moi.id, photo.dig("auteur", "id")
    assert_match %r{disposition=attachment}, photo["telechargement"]
    assert_equal @a_deux.id, json.dig("conversation", "id")

    autre = PingConversation.one_on_one(hub: @hub, users: [ @autre, @tiers ])
    get "/api/v1/my/messaging/pings/#{autre.id}/files"
    assert_response :not_found
  end

  test "les portes /ouvrir/salon et /ouvrir/ping sont retirées ; l'en-tête ne porte plus de lien v1" do
    get "/ouvrir/ping/#{@a_deux.id}"
    assert_response :not_found
    get "/ouvrir/salon/1"
    assert_response :not_found
    get "/api/v1/my/messaging/pings/#{@a_deux.id}"
    assert_not json["conversation"].key?("v1")
  end
end
