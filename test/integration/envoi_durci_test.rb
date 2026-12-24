require "test_helper"

# Suite de #286 : le durcissement des envois de fichiers (relecture de sécurité).
# - le marqueur `api_upload` ne se forge pas par le point d'entrée natif d'ActiveStorage ;
# - les photos d'une mission se résolvent par `ApiDirectUpload.blob_for!` (propriétaire,
#   hub, usage), côté portail (admin en session) comme côté équipe (jeton) ;
# - une photo déjà attachée à la mission reste conservable.
# Personnes fictives.
class EnvoiDurciTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze
  PNG = File.binread(Rails.root.join("test/fixtures/files/avatar.png")).freeze

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @admin_user = users(:one)
    @autre_user = users(:two)
    @mission = Mission.create!(hub: @hub, title: "Tenir la grainothèque", places: 1)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def json = JSON.parse(response.body)
  def code = json.dig("error", "code")

  def reserver!(user: @admin_user, hub: @hub, purpose: "mission_photo", octets: PNG, envoyer: true)
    blob = ApiDirectUpload.reserve!(user: user, hub: hub, filename: "photo.png", byte_size: octets.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(octets), content_type: "image/png", purpose: purpose)
    blob.upload(StringIO.new(octets)) if envoyer
    blob.signed_id
  end

  # --- 1. Le marqueur forgé -------------------------------------------------

  def forger(marqueur)
    post "/rails/active_storage/direct_uploads", as: :json,
         params: { blob: { filename: "faux.png", byte_size: PNG.bytesize, checksum: OpenSSL::Digest::MD5.base64digest(PNG),
                           content_type: "image/png", metadata: { "api_upload" => marqueur, "autre" => "reste" } } }
    assert_response :success, response.body
    ActiveStorage::Blob.find_signed(json["signed_id"])
  end

  test "le point d'entrée natif retire le marqueur forgé : un blob de membre ne s'attache pas" do
    membre = @autre_user.member
    blob = forger({ "member_id" => membre.id, "hub_id" => @hub.id, "purpose" => "mission_photo" })
    assert_nil blob.metadata["api_upload"]
    assert_equal "reste", blob.metadata["autre"], "les autres métadonnées passent"
    assert_raises(ApiDirectUpload::Refused) do
      ApiDirectUpload.blob_for!(blob.signed_id, member: membre, hub: @hub, purpose: "mission_photo")
    end
  end

  test "le point d'entrée natif retire le marqueur forgé : un blob d'équipe ne s'attache pas non plus" do
    blob = forger({ "user_id" => @admin_user.id, "hub_id" => @hub.id, "purpose" => "training_document" })
    assert_nil blob.metadata["api_upload"]
    blob.upload(StringIO.new(PNG))
    assert_raises(ApiDirectUpload::Refused) do
      ApiDirectUpload.blob_for!(blob.signed_id, user: @admin_user, hub: @hub, purpose: "training_document")
    end
    assert_raises(ApiDirectUpload::Refused) { ApiDirectUpload.blob_for!(blob.signed_id, user: @admin_user, hub: @hub) }
  end

  # --- 3. Photos de mission, côté portail (admin en session) -----------------

  def enregistrer_portail(photos, mission: @mission)
    sign_in_as @admin_user
    patch "/api/v1/my/missions/#{mission.id}", params: { mission: { title: mission.title, photos: photos } },
                                               headers: ORIGINE.dup, as: :json
  end

  test "portail : un envoi normal pour l'usage mission_photo est accepté" do
    enregistrer_portail([ { image: reserver!, caption: "La grainothèque" } ])
    assert_response :success, response.body
    photo = @mission.reload.photos.sole
    assert_equal [ "La grainothèque", "image/png" ], [ photo.caption, photo.image.blob.content_type ]
  end

  test "portail : le signed_id d'une autre personne, d'un autre hub ou d'un autre usage est refusé" do
    autre_hub = Hub.create!(name: "Hub d'ailleurs", slug: "ailleurs-#{SecureRandom.hex(3)}")
    {
      "autre personne" => reserver!(user: @autre_user),
      "autre hub" => reserver!(hub: autre_hub),
      "autre usage" => reserver!(purpose: "marketplace_photo"),
      "blob étranger" => ActiveStorage::Blob.create_and_upload!(io: StringIO.new(PNG), filename: "x.png").signed_id,
      "octets absents" => reserver!(envoyer: false)
    }.each do |cas, signed_id|
      enregistrer_portail([ { image: signed_id } ])
      assert_response :unprocessable_content, cas
      assert_includes %w[invalid_signed_id upload_incomplete], code, cas
      assert_empty @mission.reload.photos, cas
    end
  end

  test "portail : des octets qui ne sont pas une image sont refusés, quoi que le blob annonce" do
    enregistrer_portail([ { image: reserver!(octets: "<html><script>alert(1)</script></html>") } ])
    assert_response :unprocessable_content
    assert_equal "not_an_image", code
    assert_empty @mission.reload.photos
  end

  test "portail : une photo déjà attachée à la mission reste conservable, par son signed_id comme par son id" do
    @mission.assign_rows(photos: { "a" => { "image" => Rack::Test::UploadedFile.new(file_fixture("avatar.png"), "image/png"), "caption" => "Avant" } })
    @mission.save!
    existante = @mission.photos.sole
    enregistrer_portail([ { image: existante.image.blob.signed_id, caption: "Gardée" } ])
    assert_response :success, response.body
    assert_equal [ existante.id ], @mission.reload.photos.map(&:id)
    assert_equal "Gardée", existante.reload.caption
    assert existante.image.attached?

    enregistrer_portail([ { id: existante.id, caption: "Par id" }, { image: reserver!, caption: "Nouvelle" } ])
    assert_response :success, response.body
    assert_equal [ "Par id", "Nouvelle" ], @mission.reload.photos.map(&:caption)
    assert_equal existante.id, @mission.photos.first.id
  end

  test "portail : la photo d'une AUTRE mission ne se réutilise pas" do
    autre = Mission.create!(hub: @hub, title: "Autre mission", places: 1)
    autre.assign_rows(photos: { "a" => { "image" => Rack::Test::UploadedFile.new(file_fixture("avatar.png"), "image/png") } })
    autre.save!
    enregistrer_portail([ { image: autre.photos.sole.image.blob.signed_id } ])
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code
    assert_empty @mission.reload.photos
  end

  test "portail : à la création, la photo d'un autre membre est refusée et rien n'est créé" do
    sign_in_as @admin_user
    assert_no_difference -> { Mission.count } do
      post "/api/v1/my/missions", headers: ORIGINE.dup, as: :json,
           params: { mission: { hub_id: @hub.id, title: "Nouvelle", places: 1, photos: [ { image: reserver!(user: @autre_user) } ] } }
    end
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code

    assert_difference -> { Mission.count }, 1 do
      post "/api/v1/my/missions", headers: ORIGINE.dup, as: :json,
           params: { mission: { hub_id: @hub.id, title: "Nouvelle", places: 1, photos: [ { image: reserver!, caption: "Ok" } ] } }
    end
    assert_response :created, response.body
  end

  # --- 3 bis. Côté équipe (jeton) --------------------------------------------

  def entetes(user)
    jeton = ApiToken.create!(user: user, hub: @hub, name: "cli-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{jeton.raw_token}" }
  end

  test "équipe : le signed_id d'un autre est refusé, un envoi normal accepté, la photo existante conservée" do
    patch "/api/v1/missions/#{@mission.id}", headers: entetes(@admin_user), as: :json,
          params: { photos: [ { image: reserver!(user: @autre_user) } ] }
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", code
    assert_empty @mission.reload.photos

    patch "/api/v1/missions/#{@mission.id}", headers: entetes(@admin_user), as: :json,
          params: { photos: [ { image: reserver!, caption: "Équipe" } ] }
    assert_response :success, response.body
    photo = @mission.reload.photos.sole

    patch "/api/v1/missions/#{@mission.id}", headers: entetes(@admin_user), as: :json,
          params: { photos: [ { image: photo.image.blob.signed_id, caption: "Conservée" } ] }
    assert_response :success, response.body
    assert_equal [ [ photo.id, "Conservée" ] ], @mission.reload.photos.map { [ _1.id, _1.caption ] }
  end
end
