require "test_helper"

# v2, l'annuaire de l'Espace Membre (GET /api/v1/my/directory et /my/directory/:id),
# jumeau de l'écran My Semisto `MySemisto::DirectoryController`. Ce que ce banc gèle :
# - l'opt-in EST le filtre (ISC-213) : seuls les membres visibles avec une
#   adresse apparaissent, tous hubs, triés par nom ; un opt-out donne 404 sur
#   sa fiche, même par URL directe ;
# - les compteurs (membres, communes), la lettre de chaque visage, les dix
#   compétences les plus portées, la COMMUNE (jamais l'adresse) et la position
#   de la commune (jamais celle du membre : les coordonnées précises ne sortent
#   ni de la liste, ni de la fiche, ni de `moi`) ;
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

  def lire
    get "/api/v1/my/directory"
    assert_response :success
    body["directory"]
  end

  def membre(name, city: "", visible: true, expertise: [], lat: nil, lng: nil, **attrs)
    Member.create!(name: name, email: "#{name.parameterize}@exemple.org", city: city, visible_in_directory: visible,
                   expertise: expertise, latitude: lat, longitude: lng, **attrs)
  end

  test "l'opt-in est le filtre : visibles avec une adresse, tous hubs, triés par nom" do
    membre("Zoé Fictive", city: "Liège", expertise: [ "Greffe" ])
    membre("Ali Exemple", city: "Les 4 Sources, Yvoir", expertise: [ "greffe", "Mares" ], lat: 50.32, lng: 4.88)
    membre("Discret Absent", city: "Wavre", visible: false)
    membre("Élise Accent")
    noms = lire["membres"].map { _1["nom"] }
    assert_includes noms, "Zoé Fictive"
    assert_includes noms, "Camille Essai"
    assert_not_includes noms, "Discret Absent"
    assert_equal noms, Member.where(visible_in_directory: true).where.not(email: [ nil, "" ]).order(:name).pluck(:name)
  end

  test "un visage : lettre, commune (jamais l'adresse), position, compétences ; les compteurs et les compétences populaires" do
    membre("Ali Exemple", city: "Les 4 Sources, Yvoir", expertise: [ " Greffe ", "Mares" ], lat: 50.32, lng: 4.88, bio: "<p>Je greffe <b>tout</b>.</p>")
    membre("Élise Accent", city: "Yvoir", expertise: [ "greffe" ])
    d = lire
    ali = d["membres"].find { _1["nom"] == "Ali Exemple" }
    assert_equal "A", ali["lettre"]
    assert_equal "Yvoir", ali["commune"]
    assert_equal "Les 4 Sources, Yvoir", ali["ville"]
    assert_equal [ 50.32, 4.88 ], ali["position"]
    assert_equal [ "Greffe", "Mares" ], ali["competences"]
    assert_equal "Je greffe tout.", ali["bio"]
    assert_equal "E", d["membres"].find { _1["nom"] == "Élise Accent" }["lettre"]
    assert_nil d["membres"].find { _1["nom"] == "Élise Accent" }["position"]
    assert_not ali.key?("email"), "l'adresse ne sort que sur la fiche, comme la v1"

    total = Member.where(visible_in_directory: true).where.not(email: [ nil, "" ]).count
    assert_equal total, d["stats"]["membres"]
    assert_operator d["stats"]["communes"], :>=, 2
    greffe = d["populaires"].find { _1["cle"] == "greffe" }
    assert_equal 2, greffe["nombre"]
    assert_equal({ "id" => @member.id, "commune" => "Namur", "position" => [ 50.46, 4.87 ] }, d["moi"])
  end

  test "la position est celle de la commune : les coordonnées précises ne sortent jamais, ni de la liste, ni de la fiche, ni de moi" do
    @member.update!(latitude: 50.466912, longitude: 4.867531)
    noe = membre("Noé Fictif", city: "Chemin du Moulin 2, namur", lat: 50.472345, lng: 4.873456)
    ali = membre("Ali Exemple", city: "Les 4 Sources, Yvoir", lat: 50.327891, lng: 4.881234)
    sans_ville = membre("Sans Ville", lat: 50.611111, lng: 5.522222)

    get "/api/v1/my/directory"
    assert_response :success
    brut = response.body
    %w[50.466912 4.867531 50.472345 4.873456 50.327891 4.881234 50.611111 5.522222 50.4669 50.4723 4.8675 4.8735].each do |precis|
      assert_not_includes brut, precis, "une coordonnée précise sort de l'annuaire"
    end
    d = body["directory"]
    namur = [ 50.47, 4.87 ] # la moyenne des deux Namurois, arrondie : « namur » et « Namur » sont une commune
    assert_equal namur, d["membres"].find { _1["id"] == @member.id }["position"]
    assert_equal namur, d["membres"].find { _1["id"] == noe.id }["position"]
    assert_equal namur, d["moi"]["position"], "même sa propre position sort à la commune"
    assert_equal [ 50.33, 4.88 ], d["membres"].find { _1["id"] == ali.id }["position"]
    assert_equal [ 50.61, 5.52 ], d["membres"].find { _1["id"] == sans_ville.id }["position"]
    d["membres"].filter_map { _1["position"] }.flatten.each do |c|
      assert_equal c.round(AnnuaireMembres::PRECISION), c, "une position plus fine que la commune"
    end

    [ noe, ali, sans_ville, @member ].each do |m|
      get "/api/v1/my/directory/#{m.id}"
      assert_response :success
      %w[50.466912 4.867531 50.472345 4.873456 50.327891 4.881234 50.611111 5.522222].each do |precis|
        assert_not_includes response.body, precis, "une coordonnée précise sort de la fiche de #{m.name}"
      end
    end
    get "/api/v1/my/directory/#{noe.id}"
    assert_equal namur, body.dig("member", "position")
  end

  test "hors de l'annuaire, sa propre position sort tout de même arrondie" do
    @member.update!(visible_in_directory: false, latitude: 50.466912, longitude: 4.867531)
    get "/api/v1/my/directory"
    assert_not_includes response.body, "50.466912"
    assert_equal [ 50.47, 4.87 ], body.dig("directory", "moi", "position")
  end

  test "l'invitation à s'y ajouter, pour un membre de l'association qui n'y figure pas" do
    assert_not lire["invitation_annuaire"]
    @member.update!(visible_in_directory: false, directory_invite_snoozed_at: nil)
    d = lire
    assert d["invitation_annuaire"]
    assert_not_includes d["membres"].map { _1["id"] }, @member.id
  end

  test "la fiche : coordonnées, LinkedIn sûr, compétences, activités suivies, et un opt-out en 404" do
    noe = membre("Noé Fictif", city: "Namur", expertise: [ "Mares" ], phone: "0470 12 34 56", bio: "<p>Bonjour</p><script>x()</script>")
    noe.update_columns(linkedin_url: "javascript:alert(1)") # une valeur ancienne, d'avant la validation
    get "/api/v1/my/directory/#{noe.id}"
    assert_response :success
    f = body["member"]
    assert_equal "noe-fictif@exemple.org", f["email"]
    assert_equal "0470 12 34 56", f["telephone"]
    assert_equal "0470123456", f["tel"]
    assert_nil f["linkedin"], "un lien qui n'est pas web ne sort pas"
    assert_not_includes f["bio_html"], "<script"
    assert_equal [], f["activites"]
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
    noe = membre("Noé Fictif", city: "Namur")
    suivie = Project.create!(hub: @hub, name: "Taille douce des fruitiers", kind: "academy", creator: @user, academy_status: "confirmed")
    liste = suivie.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = Contact.create!(hub: @hub, member: noe, kind: "person", first_name: "Noé", last_name: "Fictif", email: noe.email)
    Recording.compose!(bucket: suivie, creator: @user, parent: liste, recordable: Participant.new(contact: contact, status: "registered"), title: "Noé")
    Project.create!(hub: @hub, name: "Une autre activité", kind: "academy", creator: @user, academy_status: "confirmed")
    get "/api/v1/my/directory/#{noe.id}"
    assert_equal [ "Taille douce des fruitiers" ], body.dig("member", "activites").map { _1["nom"] }
    assert body.dig("member", "activites", 0, "dates").present?
  end

  test "« Envoyer des Semos » quand les deux ont un portefeuille ouvert dans le même hub" do
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    autre = User.create!(email_address: "noe.semos@exemple.org", password: "password")
    autre.member.update!(name: "Noé Semos", visible_in_directory: true)
    Membership.create!(user: autre, hub: @hub, role: "member")
    [ @member, autre.member ].each { Semos::Wallet.activate!(_1, accepted_version: SemosCharter::VERSION) }
    get "/api/v1/my/directory/#{autre.member.id}"
    assert_equal true, body.dig("member", "semos")
  end

  test "réservé aux membres de l'association ; sans fiche 404 ; sans session 401 ; un jeton sans projecto 403" do
    @member.member_enrollments.destroy_all
    get "/api/v1/my/directory"
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")
    get "/api/v1/my/directory/#{@member.id}"
    assert_response :forbidden

    sans = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: sans, role: "member")
    sans.update_columns(member_id: nil)
    sign_in_as sans
    get "/api/v1/my/directory"
    assert_response :not_found
    assert_equal "no_member", body.dig("error", "code")

    reset!
    get "/api/v1/my/directory"
    assert_response :unauthorized

    jeton = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/directory", headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end

  test "en prise d'identité : l'annuaire se lit même pour un non-membre, sans invitation" do
    cible = users(:two)
    cible.member.update!(visible_in_directory: false, directory_invite_snoozed_at: nil)
    cible.member.member_enrollments.destroy_all
    @user.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: cible.id, hub_id: @hub.id }
    assert_equal cible, ImpersonationSession.order(:id).last.target_user
    d = lire
    assert_not d["invitation_annuaire"]
    assert_equal cible.member.id, d["moi"]["id"]
  end
end
