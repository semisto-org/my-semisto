require "test_helper"

# v2, l'annuaire de l'Espace Membre (GET /api/v1/my/directory et /my/directory/:id),
# jumeau de l'écran My Semisto `MySemisto::DirectoryController`. Ce que ce banc gèle :
# - l'opt-in EST le filtre (ISC-213) : seuls les membres visibles avec une
#   adresse apparaissent, tous hubs, triés par nom ; un opt-out donne 404 sur
#   sa fiche, même par URL directe ;
# - les compteurs (membres, communes), la lettre de chaque visage, les dix
#   compétences les plus portées, la COMMUNE (jamais l'adresse) et la position
#   de la commune (jamais celle du membre : les coordonnées précises ne sortent
#   ni de la liste, ni de la fiche, ni de `me`) ;
# - la fiche : bio, coordonnées, LinkedIn sûr, compétences, activités SUIVIES
#   (inscriptions, pas l'union des accès), « Envoyer des Semos » quand la v1
#   l'offre ;
# - réservé aux membres de l'association (403 not_a_member), sauf en prise
#   d'identité ; sans fiche membre 404 ; un jeton sans projecto 403.
# Personnes fictives.
class ApiMyDirectoryTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.zone.local(2026, 11, 4, 9, 0)
    @user = users(:one)
    @member = @user.member
    @hub = hubs(:wallonie)
    @member.update!(name: "Camille Essai", city: "Rue des Tilleuls 4, Namur", latitude: 50.46, longitude: 4.87, visible_in_directory: true)
    sign_in_as @user
  end

  teardown { travel_back }

  def body = JSON.parse(response.body)

  def read
    get "/api/v1/my/directory"
    assert_response :success
    body["directory"]
  end

  # Le point d'une commune, tel que le flux de géocodage l'a gardé (géocodé sur
  # le seul nom de la commune, hors requête).
  def municipality!(name, lat, lng)
    CommunePosition.create!(key: CommunePosition.key_of(name), name: name, latitude: lat, longitude: lng, geocoded_at: Time.current)
  end

  def member(name, city: "", visible: true, expertise: [], lat: nil, lng: nil, **attrs)
    Member.create!(name: name, email: "#{name.parameterize}@exemple.org", city: city, visible_in_directory: visible,
                   expertise: expertise, latitude: lat, longitude: lng, **attrs)
  end

  test "l'opt-in est le filtre : visibles avec une adresse, tous hubs, triés par nom" do
    member("Zoé Fictive", city: "Liège", expertise: [ "Greffe" ])
    member("Ali Exemple", city: "Les 4 Sources, Yvoir", expertise: [ "greffe", "Mares" ], lat: 50.32, lng: 4.88)
    member("Discret Absent", city: "Wavre", visible: false)
    member("Élise Accent")
    names = read["members"].map { _1["name"] }
    assert_includes names, "Zoé Fictive"
    assert_includes names, "Camille Essai"
    assert_not_includes names, "Discret Absent"
    assert_equal names, Member.where(visible_in_directory: true).where.not(email: [ nil, "" ]).order(:name).pluck(:name)
  end

  test "un visage : lettre, commune (jamais l'adresse), position, compétences ; les compteurs et les compétences populaires" do
    municipality!("Yvoir", 50.3214, 4.8789)
    municipality!("Namur", 50.4628, 4.8682)
    member("Ali Exemple", city: "Les 4 Sources, Yvoir", expertise: [ " Greffe ", "Mares" ], lat: 50.32, lng: 4.88, bio: "<p>Je greffe <b>tout</b>.</p>")
    member("Élise Accent", city: "Yvoir", expertise: [ "greffe" ])
    d = read
    ali = d["members"].find { _1["name"] == "Ali Exemple" }
    assert_equal "A", ali["letter"]
    assert_equal "Yvoir", ali["municipality"]
    assert_equal "Les 4 Sources, Yvoir", ali["city"]
    assert_equal [ 50.32, 4.88 ], ali["position"]
    assert_equal [ "Greffe", "Mares" ], ali["skills"]
    assert_equal "Je greffe tout.", ali["bio"]
    assert_equal "E", d["members"].find { _1["name"] == "Élise Accent" }["letter"]
    # Sans coordonnées à elle, Élise est tout de même dans sa commune : seul son nom compte.
    assert_equal [ 50.32, 4.88 ], d["members"].find { _1["name"] == "Élise Accent" }["position"]
    assert_not ali.key?("email"), "l'adresse ne sort que sur la fiche, comme la v1"

    total = Member.where(visible_in_directory: true).where.not(email: [ nil, "" ]).count
    assert_equal total, d["stats"]["members"]
    assert_operator d["stats"]["municipalities"], :>=, 2
    registry = d["popular"].find { _1["key"] == "greffe" }
    assert_equal 2, registry["number"]
    assert_equal({ "id" => @member.id, "municipality" => "Namur", "municipality_key" => "namur", "position" => [ 50.46, 4.87 ] }, d["me"])
    assert_equal "yvoir", ali["municipality_key"]
  end

  PRECISE = %w[50.466912 4.867531 50.472345 4.873456 50.327891 4.881234 50.611111 5.522222 50.4669 50.4723 4.8675 4.8735 50.3279 4.8812].freeze

  def without_precise_coordinates!(body, either)
    PRECISE.each { assert_not_includes body, _1, "une coordonnée précise sort de #{either}" }
  end

  test "la position est celle de la commune géocodée sur son nom : rien des coordonnées des membres ne sort" do
    municipality!("Namur", 50.4628, 4.8682)
    municipality!("Yvoir", 50.3214, 4.8789)
    @member.update!(latitude: 50.466912, longitude: 4.867531)
    noe = member("Noé Fictif", city: "Chemin du Moulin 2, namur", lat: 50.472345, lng: 4.873456)
    ali = member("Ali Exemple", city: "Les 4 Sources, Yvoir", lat: 50.327891, lng: 4.881234)

    get "/api/v1/my/directory"
    assert_response :success
    without_precise_coordinates!(response.body, "l'annuaire")
    d = body["directory"]
    namur = [ 50.46, 4.87 ] # le point de « Namur », pas la moyenne de ses membres (qui donnerait 50.47)
    assert_equal namur, d["members"].find { _1["id"] == @member.id }["position"]
    assert_equal namur, d["members"].find { _1["id"] == noe.id }["position"], "« namur » et « Namur » sont une commune"
    assert_equal namur, d["me"]["position"], "même sa propre position sort à la commune"
    assert_equal [ 50.32, 4.88 ], d["members"].find { _1["id"] == ali.id }["position"]
    d["members"].filter_map { _1["position"] }.flatten.each do |c|
      assert_equal c.round(MemberDirectory::PRECISION), c, "une position plus fine que la commune"
    end

    [ noe, ali, @member ].each do |m|
      get "/api/v1/my/directory/#{m.id}"
      assert_response :success
      without_precise_coordinates!(response.body, "la fiche de #{m.name}")
    end
  end

  test "un membre seul dans sa commune sort au point de la commune, sans rapport avec le sien" do
    municipality!("Gembloux", 50.5614, 4.6983)
    single = member("Seul Fictif", city: "Rue du Bois 12, Gembloux", lat: 50.611111, lng: 5.522222)
    get "/api/v1/my/directory"
    without_precise_coordinates!(response.body, "l'annuaire")
    assert_equal [ 50.56, 4.70 ], body["directory"]["members"].find { _1["id"] == single.id }["position"]
  end

  test "sans ville, ou commune pas encore géocodée : pas d'épingle, même avec des coordonnées" do
    without_city = member("Sans Ville", lat: 50.611111, lng: 5.522222)
    unknown = member("Commune Inconnue", city: "Nulle-part-sur-Meuse", lat: 50.327891, lng: 4.881234)
    CommunePosition.create!(key: "introuvable", name: "Introuvable", geocoded_at: Time.current)
    not_found = member("Ville Introuvable", city: "Introuvable", lat: 50.472345, lng: 4.873456)
    d = read
    [ without_city, unknown, not_found ].each do |m|
      assert_nil d["members"].find { _1["id"] == m.id }["position"], "#{m.name} a une épingle"
    end
    without_precise_coordinates!(response.body, "l'annuaire")
  end

  test "rendre un membre visible ou invisible ne déplace pas le point de sa commune" do
    municipality!("Namur", 50.4628, 4.8682)
    other = member("Autre Fictif", city: "Namur", lat: 50.499999, lng: 4.899999)
    before = read["members"].find { _1["id"] == @member.id }["position"]
    other.update!(visible_in_directory: false)
    after = read["members"].find { _1["id"] == @member.id }["position"]
    assert_equal [ 50.46, 4.87 ], before
    assert_equal before, after
  end

  test "une page vue ne géocode jamais : aucun appel sortant" do
    CityGeocoder.transport = Object.new.tap { |t| def t.get_json(_) = raise("appel sortant pendant une requête") }
    member("Noé Fictif", city: "Commune Jamais Vue", lat: 50.47, lng: 4.87)
    read
    get "/api/v1/my/directory/#{@member.id}"
    assert_response :success
    assert_not CommunePosition.exists?(key: "commune jamais vue")
  ensure
    CityGeocoder.transport = nil
  end

  test "hors de l'annuaire, sa propre position sort tout de même à la commune" do
    municipality!("Namur", 50.4628, 4.8682)
    @member.update!(visible_in_directory: false, latitude: 50.466912, longitude: 4.867531)
    get "/api/v1/my/directory"
    without_precise_coordinates!(response.body, "l'annuaire")
    assert_equal [ 50.46, 4.87 ], body.dig("directory", "me", "position")
  end

  test "l'invitation à s'y ajouter, pour un membre de l'association qui n'y figure pas" do
    assert_not read["directory_invitation"]
    @member.update!(visible_in_directory: false, directory_invite_snoozed_at: nil)
    d = read
    assert d["directory_invitation"]
    assert_not_includes d["members"].map { _1["id"] }, @member.id
  end

  test "la fiche : coordonnées, LinkedIn sûr, compétences, activités suivies, et un opt-out en 404" do
    noe = member("Noé Fictif", city: "Namur", expertise: [ "Mares" ], phone: "0470 12 34 56", bio: "<p>Bonjour</p><script>x()</script>")
    noe.update_columns(linkedin_url: "javascript:alert(1)") # une valeur ancienne, d'avant la validation
    get "/api/v1/my/directory/#{noe.id}"
    assert_response :success
    f = body["member"]
    assert_equal "noe-fictif@exemple.org", f["email"]
    assert_equal "0470 12 34 56", f["phone"]
    assert_equal "0470123456", f["dialable"]
    assert_nil f["linkedin"], "un lien qui n'est pas web ne sort pas"
    assert_not_includes f["bio_html"], "<script"
    assert_equal [], f["activities"]
    assert_equal false, f["semos"]

    noe.update!(linkedin_url: "linkedin.com/in/noe-fictif")
    get "/api/v1/my/directory/#{noe.id}"
    assert_equal "https://linkedin.com/in/noe-fictif", body.dig("member", "linkedin")

    noe.update!(visible_in_directory: false)
    get "/api/v1/my/directory/#{noe.id}"
    assert_response :not_found
    get "/api/v1/my/directory/999999999"
    assert_response :not_found
  end

  test "les activités suivies : celles où le membre est inscrit, pas celles qu'il coordonne" do
    noe = member("Noé Fictif", city: "Namur")
    followed = Project.create!(hub: @hub, name: "Taille douce des fruitiers", kind: "academy", creator: @user, academy_status: "confirmed")
    list = followed.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = Contact.create!(hub: @hub, member: noe, kind: "person", first_name: "Noé", last_name: "Fictif", email: noe.email)
    Recording.compose!(bucket: followed, creator: @user, parent: list, recordable: Participant.new(contact: contact, status: "registered"), title: "Noé")
    Project.create!(hub: @hub, name: "Une autre activité", kind: "academy", creator: @user, academy_status: "confirmed")
    get "/api/v1/my/directory/#{noe.id}"
    assert_equal [ "Taille douce des fruitiers" ], body.dig("member", "activities").map { _1["name"] }
    assert body.dig("member", "activities", 0, "dates").present?
  end

  test "« Envoyer des Semos » quand les deux ont un portefeuille ouvert dans le même hub" do
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    other = User.create!(email_address: "noe.semos@exemple.org", password: "password")
    other.member.update!(name: "Noé Semos", visible_in_directory: true)
    Membership.create!(user: other, hub: @hub, role: "member")
    [ @member, other.member ].each { Semos::Wallet.activate!(_1, accepted_version: SemosCharter::VERSION) }
    get "/api/v1/my/directory/#{other.member.id}"
    assert_equal true, body.dig("member", "semos")
  end

  test "réservé aux membres de l'association ; sans fiche 404 ; sans session 401 ; un jeton sans projecto 403" do
    @member.member_enrollments.destroy_all
    get "/api/v1/my/directory"
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")
    get "/api/v1/my/directory/#{@member.id}"
    assert_response :forbidden

    without = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: without, role: "member")
    without.update_columns(member_id: nil)
    sign_in_as without
    get "/api/v1/my/directory"
    assert_response :not_found
    assert_equal "no_member", body.dig("error", "code")

    reset!
    get "/api/v1/my/directory"
    assert_response :unauthorized

    token = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/directory", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end

  test "en prise d'identité : l'annuaire se lit même pour un non-membre, sans invitation" do
    target = users(:two)
    target.member.update!(visible_in_directory: false, directory_invite_snoozed_at: nil)
    target.member.member_enrollments.destroy_all
    @user.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    assert_equal target, ImpersonationSession.order(:id).last.target_user
    d = read
    assert_not d["directory_invitation"]
    assert_equal target.member.id, d["me"]["id"]
  end
end
