require "test_helper"

# v2, « Mon profil » de l'Espace Membre (GET/PATCH /api/v1/my/profile et ses
# interrupteurs), jumeau de l'écran My Semisto `MySemisto::ProfileController`.
# Ce que ce banc gèle :
# - la fiche se lit et s'écrit comme en v1 : prénom et nom (le compte suit),
#   bio réduite à gras et italique, compétences propres, ville géocodée à
#   l'enregistrement, LinkedIn http(s) seulement ; une clé absente ne change rien ;
# - les refus au champ : e-mail déjà pris, prénom vide, LinkedIn qui n'est pas
#   une adresse web, et un type inattendu ;
# - la photo : MON envoi direct, une vraie image (les octets, pas le nom),
#   5 Mo au plus ; elle se retire ;
# - les interrupteurs : annuaire, stage (personne invitée seulement, localisée),
#   « Qui a semé » (membre de l'association seulement) ;
# - les portes du portail : 404 sans fiche, 403 hors du portail, 401, un jeton
#   sans projecto ; la prise d'identité lit et corrige, comme la v1 ;
# - une écriture portée par la session exige la même origine.
# Personnes fictives.
class ApiMyProfileTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze
  PNG = "\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x06\x00\x00\x00\x1f\x15\xc4\x89".b

  class FakeGeocoder
    def get_json(params) = params[:q] == "Namur" ? [ { "lat" => "50.4674", "lon" => "4.872" } ] : []
  end

  setup do
    @user = users(:one)
    @member = @user.member
    @hub = hubs(:wallonie)
    unless @member.asbl_member?
      MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    end
    @member.update!(name: "Camille Essai", city: "", latitude: nil, longitude: nil, visible_in_directory: false, bio: "", expertise: [])
    CityGeocoder.transport = FakeGeocoder.new
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  teardown { CityGeocoder.transport = nil }

  def body = JSON.parse(response.body)
  def ecrire(verb, path, params = {}) = send(verb, path, params: params, headers: SAME_ORIGIN, as: :json)

  def read
    get "/api/v1/my/profile"
    assert_response :success
    body["member_profile"]
  end

  def envoi(bytes, nom: "photo.png", type: "image/png", user: @user)
    blob = ApiDirectUpload.reserve!(user: user, hub: @hub, filename: nom, byte_size: bytes.bytesize,
                                    checksum: OpenSSL::Digest::MD5.base64digest(bytes), content_type: type)
    blob.upload(StringIO.new(bytes))
    blob.signed_id
  end

  test "la fiche : noms, coordonnées, initiales et couleur, et les interrupteurs de la personne" do
    p = read
    assert_equal "Camille", p["first_name"]
    assert_equal "Essai", p["last_name"]
    assert_equal @member.email, p["email"]
    assert_equal "CE", p["avatar"]["initials"]
    assert_nil p["avatar"]["url"]
    assert_not p["visible_in_directory"]
    assert p["asbl_member"]
    assert_nil p["internship"], "le stage n'existe que pour une personne invitée"
    assert_equal true, p["heroes"]["shown"]
    assert_equal I18n.t("missions.profile.status_on"), p["heroes"]["status"]
  end

  test "enregistrer : noms (le compte suit), bio réduite, compétences propres, ville géocodée, LinkedIn" do
    ecrire :patch, "/api/v1/my/profile", first_name: " Ada ", last_name: "Lovelace", bio: "<h2>Moi</h2><p>Je <strong>greffe</strong><script>x</script></p>",
                                         city: "Namur", linkedin_url: "https://www.linkedin.com/in/ada-exemple", expertise: [ " Greffe ", "", "Greffe", "Mares" ],
                                         phone: "+32 470 00 00 00"
    assert_response :success
    assert_equal I18n.t("my_semisto.profile.saved"), body["notice"]
    p = body["member_profile"]
    assert_equal "Ada Lovelace", @member.reload.name
    assert_equal "Ada", @user.reload.first_name
    assert p["bio_html"].start_with?("<p>Moi</p><p>Je <strong>greffe</strong>"), p["bio_html"]
    assert_no_match(/<script|<h2/, p["bio_html"])
    assert_equal [ "Greffe", "Mares" ], p["expertise"]
    assert_equal "Namur", p["city"]
    assert p["located"]
    assert_in_delta 50.4674, @member.latitude.to_f, 0.001
    assert_equal "https://www.linkedin.com/in/ada-exemple", p["linkedin_url"]

    # Une clé absente ne change rien.
    ecrire :patch, "/api/v1/my/profile", phone: "+32 471 11 11 11"
    assert_response :success
    assert_equal "Ada Lovelace", @member.reload.name
    assert_equal [ "Greffe", "Mares" ], @member.expertise
  end

  test "changer de ville vers une commune inconnue enfile la passe des communes, comme le formulaire v1" do
    assert_enqueued_with(job: MunicipalityGeocodeJob) do
      ecrire :patch, "/api/v1/my/profile", city: "Rue du Bois 12, Namur"
    end
    assert_response :success

    CommunePosition.create!(key: "namur", name: "Namur", latitude: 50.4628, longitude: 4.8682, geocoded_at: Time.current)
    assert_no_enqueued_jobs(only: MunicipalityGeocodeJob) do
      ecrire :patch, "/api/v1/my/profile", city: "Rue du Bois 14, Namur" # commune connue
      ecrire :patch, "/api/v1/my/profile", phone: "+32 471 11 11 11" # ville inchangée
    end
  end

  test "les refus au champ : e-mail pris, prénom vide, LinkedIn qui n'est pas une adresse web, types" do
    Member.create!(name: "Autre Personne", email: "autre@exemple.org")
    ecrire :patch, "/api/v1/my/profile", email: "AUTRE@exemple.org"
    assert_response :unprocessable_content
    assert_equal [ I18n.t("my_semisto.profile.email_taken") ], body.dig("error", "fields", "email")

    ecrire :patch, "/api/v1/my/profile", first_name: "  "
    assert_response :unprocessable_content
    assert body.dig("error", "fields", "first_name").present?

    ecrire :patch, "/api/v1/my/profile", linkedin_url: "javascript:alert(1)"
    assert_response :unprocessable_content
    assert body.dig("error", "fields", "linkedin_url").present?
    assert_equal "Camille Essai", @member.reload.name

    ecrire :patch, "/api/v1/my/profile", expertise: "Greffe"
    assert_response :unprocessable_content
    ecrire :patch, "/api/v1/my/profile", bio: { "x" => 1 }
    assert_response :unprocessable_content
  end

  test "la photo : mon envoi direct, une vraie image, 5 Mo au plus ; elle se retire" do
    ecrire :patch, "/api/v1/my/profile", avatar: envoi(PNG)
    assert_response :success
    assert @member.reload.avatar_image.attached?
    assert_match %r{/rails/}, body.dig("member_profile", "avatar", "url")

    ecrire :patch, "/api/v1/my/profile", avatar: envoi("pas une image", nom: "photo.png")
    assert_response :unprocessable_content
    assert_equal [ I18n.t("my_semisto.profile.avatar.invalid") ], body.dig("error", "fields", "avatar")

    ecrire :patch, "/api/v1/my/profile", avatar: envoi(PNG, user: users(:two))
    assert_response :unprocessable_content
    assert_equal "invalid_signed_id", body.dig("error", "code")

    ecrire :delete, "/api/v1/my/profile/avatar"
    assert_response :success
    assert_nil body.dig("member_profile", "avatar", "url")
  end

  test "les interrupteurs : annuaire, « Qui a semé », stage pour une personne invitée et localisée" do
    ecrire :patch, "/api/v1/my/profile/visibility", visible_in_directory: true
    assert_response :success
    assert @member.reload.visible_in_directory?
    assert_equal I18n.t("my_semisto.profile.visibility.visible"), body["notice"]
    ecrire :patch, "/api/v1/my/profile/visibility", visible_in_directory: "oui"
    assert_response :unprocessable_content

    ecrire :patch, "/api/v1/my/profile/heroes", shown: false
    assert_response :success
    assert @member.reload.hide_from_heroes?
    assert_equal false, body.dig("member_profile", "heroes", "shown")

    ecrire :patch, "/api/v1/my/profile/internship", available: true
    assert_response :forbidden
    assert_equal "not_invited", body.dig("error", "code")

    @hub.contacts.create!(kind: "person", first_name: "Camille", last_name: "Essai", email: @member.email, member: @member, internship_invited: true)
    assert read["internship"]["location_missing"]
    ecrire :patch, "/api/v1/my/profile/internship", available: true
    assert_response :unprocessable_content
    assert_not @member.reload.internship_available?

    @member.update!(city: "Namur", latitude: 50.46, longitude: 4.87)
    ecrire :patch, "/api/v1/my/profile/internship", available: true
    assert_response :success
    assert body.dig("member_profile", "internship", "available")
    assert_equal I18n.t("internships.profile.enabled"), body["notice"]
  end

  test "« Qui a semé » est réservé aux membres de l'association, le profil reste ouvert au portail" do
    @member.member_enrollments.destroy_all
    @hub.contacts.create!(kind: "person", first_name: "Camille", last_name: "Essai", email: @member.email, member: @member, internship_invited: true)
    p = read
    assert_nil p["heroes"]
    assert_not p["asbl_member"]
    ecrire :patch, "/api/v1/my/profile/heroes", shown: false
    assert_response :forbidden
  end

  test "les portes : hors du portail 403, sans fiche 404, sans session 401, jeton sans projecto 403, autre origine 403" do
    ecrire :patch, "/api/v1/my/profile", phone: "1" # même origine : passe
    assert_response :success
    patch "/api/v1/my/profile", params: { phone: "2" }, as: :json
    assert_response :forbidden
    assert_equal "cross_origin", body.dig("error", "code")

    @member.member_enrollments.destroy_all
    get "/api/v1/my/profile"
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")

    without = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: without, role: "member")
    without.update_columns(member_id: nil)
    sign_in_as without
    get "/api/v1/my/profile"
    assert_response :not_found
    assert_equal "no_member", body.dig("error", "code")

    reset!
    get "/api/v1/my/profile"
    assert_response :unauthorized

    token = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/profile", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end

  test "un jeton ne change pas l'e-mail, l'identifiant de connexion : 403 screen_only, rien n'est enregistré" do
    token = ApiToken.create!(user: @user, name: "projecto-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    headers = { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    before = @member.email
    patch "/api/v1/my/profile", params: { email: "ailleurs@exemple.org", phone: "+32 470 99 99 99" }, headers: headers, as: :json
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
    @member.reload
    assert_equal before, @member.email
    assert_not_equal "+32 470 99 99 99", @member.phone, "rien de la requête n'est enregistré"

    # La même adresse (casse comprise) et les autres champs restent ouverts au jeton.
    patch "/api/v1/my/profile", params: { email: " #{before.upcase} ", phone: "+32 470 99 99 99" }, headers: headers, as: :json
    assert_response :success
    assert_equal "+32 470 99 99 99", @member.reload.phone

    # L'écran, lui, la change.
    ecrire :patch, "/api/v1/my/profile", email: "ailleurs@exemple.org"
    assert_response :success
    assert_equal "ailleurs@exemple.org", @member.reload.email
  end

  test "en prise d'identité : le profil de la personne se lit et se corrige, comme en v1" do
    target = users(:two)
    target.member.member_enrollments.destroy_all
    @user.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    assert_equal target.member.id, read["id"]
    ecrire :patch, "/api/v1/my/profile", phone: "+32 472 22 22 22"
    assert_response :success
    assert_equal "+32 472 22 22 22", target.member.reload.phone
  end
end
