require "test_helper"

# ISC-276/277/213 — Annuaire du portail : liste des membres OPT-IN groupés A→Z,
# fiche modale (coordonnées conditionnelles + activités suivies). Invariant central
# (ISC-213) : un membre opt-out n'apparaît dans AUCUNE réponse — ni dans le HTML de
# la liste, ni joignable par /directory/:id (404, jamais visible par URL directe).
class MySemistoDirectoryTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    @hub  = hubs(:wallonie)
    @user = users(:one)

    # P.0 — membres avec accès portail activé (ils s'y connectent).
    @alice = Member.create!(email: "alice@example.com", name: "Alice Martin", locale: "fr",
                            visible_in_directory: true, city: "Namur", phone: "+32 498 11 22 33",
                            linkedin_url: "https://www.linkedin.com/in/alice", portal_enabled: true,
                            bio: "Passionnée de greffe.", expertise: %w[greffe permaculture design animation])
    @bob = Member.create!(email: "bob@example.com", name: "Bob Nguyen", locale: "fr", portal_enabled: true,
                          visible_in_directory: true, city: "Liège", expertise: %w[design])
    @hidden = Member.create!(email: "zoe.cachee@example.com", name: "Zoé Cachée", locale: "fr",
                             visible_in_directory: false, city: "Dinant", portal_enabled: true)
    # Epic #355 P6 — le gate My Semisto est l'adhésion ASBL : ces membres se
    # connectent au portail, donc chacun reçoit une adhésion dans le hub.
    [ @alice, @bob, @hidden ].each do |m|
      MemberEnrollment.find_or_create_by!(member: m, hub: @hub) { |e| e.status = "active" }
    end
    # La carte place chacun au point de sa commune, géocodée sur son nom (Liège ne l'est pas).
    { "Namur" => [ 50.4628, 4.8682 ], "Dinant" => [ 50.2606, 4.9122 ] }.each do |name, (lat, lng)|
      CommunePosition.create!(key: CommunePosition.key_of(name), name: name, latitude: lat, longitude: lng, geocoded_at: Time.current)
    end
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def sign_in_portal(member = @alice)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  # ── Authentification ───────────────────────────────────────────────────────────
  test "an unauthenticated visitor is redirected to the portal login" do
    get "/my/directory"
    assert_redirected_to "/my/login"
    get "/my/directory/#{@alice.id}"
    assert_redirected_to "/my/login"
  end

  # ── Liste : opt-in visible, opt-out ABSENT ─────────────────────────────────────
  # 2026-10-28 — bio en gras/italique : formatée sur la fiche, en texte seul
  # sur la carte de l'annuaire.
  test "the bio keeps its bold and italic on the member page, plain text in the list" do
    @alice.update!(bio: "<p><strong>Greffeuse</strong> et <em>pépiniériste</em></p><p>Namur</p>")
    sign_in_portal
    get "/my/directory/#{@alice.id}"
    assert_select "[data-testid=member-bio] strong", text: "Greffeuse"
    assert_select "[data-testid=member-bio] em", text: "pépiniériste"
    get "/my/directory"
    assert_includes response.body, "Greffeuse et pépiniériste Namur"
    assert_not_includes response.body, "&lt;strong&gt;"
  end

  test "the list shows opt-in members and never the opted-out ones" do
    sign_in_portal
    get "/my/directory"
    assert_response :success
    assert_match "Alice Martin", response.body
    assert_match "Bob Nguyen", response.body
    # ISC-213 — l'opt-out ne fuite NULLE PART dans le HTML (nom ni e-mail).
    assert_no_match "Zoé Cachée", response.body
    assert_no_match(/zoe\.cachee@example\.com/, response.body)
  end

  test "the stats bar counts members and distinct cities" do
    sign_in_portal
    get "/my/directory"
    assert_match I18n.t("my_semisto.directory.stats.members", count: 2), response.body
    assert_match I18n.t("my_semisto.directory.stats.cities", count: 2), response.body
  end

  test "members are split into alphabetical groups" do
    sign_in_portal
    get "/my/directory"
    groups = css_select("[data-testid=dir-group] .my-letter").map { |n| n.text.strip }
    assert_equal %w[A B], groups
  end

  test "the empty state shows when nobody has opted in" do
    Member.where(visible_in_directory: true).update_all(visible_in_directory: false)
    sign_in_portal(@hidden) # signed-in but not listed
    get "/my/directory"
    assert_response :success
    assert_select "[data-testid=dir-empty]"
    assert_match I18n.t("my_semisto.directory.empty.title"), response.body
  end

  # ── Carte : payload JSON = géolocalisés opt-in uniquement ───────────────────────
  test "the map data only contains geolocated opt-in members" do
    @alice.update!(latitude: 50.4674, longitude: 4.8720)
    @hidden.update!(visible_in_directory: false, latitude: 50.26, longitude: 4.91)
    sign_in_portal
    get "/my/directory"
    json = css_select("script[data-my-semisto-directory-target=mapData]").first.text
    assert_match "Alice Martin", json
    assert_no_match "Bob Nguyen", json     # opt-in mais sa commune n'est pas (encore) géocodée
    assert_no_match "Zoé Cachée", json     # opt-out : jamais
    assert_match I18n.t("my_semisto.directory.map.badge", count: 1), response.body
  end

  # 2026-10-24 — les tuiles CARTO exigent désormais une clé (filigrane
  # « API KEY REQUIRED ») : le fond de carte vient d'OpenStreetMap, sans clé.
  test "the map background uses keyless OpenStreetMap tiles" do
    sign_in_portal
    get "/my/directory"
    tiles = css_select("[data-my-semisto-directory-tiles-value]").first["data-my-semisto-directory-tiles-value"]
    assert_equal "https://tile.openstreetmap.org/{z}/{x}/{y}.png", tiles
    assert_no_match "cartocdn", response.body
  end

  # ── Filtre par compétence : structure client-side rendue côté serveur ──────────
  test "member cards expose normalized skills and clickable skill-tag filter buttons" do
    sign_in_portal
    get "/my/directory"
    assert_response :success
    # data-skills = compétences NORMALISÉES (minuscules), portées par la carte.
    assert_select "[data-testid=dir-card][data-skills*=permaculture]"
    # Chaque tag est un BOUTON de filtre (aria-pressed initial = false), pas un span.
    assert_select "button[data-action='my-semisto-directory#toggleSkill'][data-skill=design][aria-pressed=false]"
  end

  test "the popular skills bar lists the most common skills as filter buttons" do
    sign_in_portal
    get "/my/directory"
    assert_select "[data-testid=dir-popular-skills]"
    # 'design' est porté par Alice ET Bob → il figure dans la barre populaire.
    assert_select "[data-testid=dir-popular-skills] button[data-skill=design][aria-pressed=false]"
  end

  test "the active-filter pill exists but stays hidden until a skill is chosen" do
    sign_in_portal
    get "/my/directory"
    assert_select "[data-testid=dir-active-filter][hidden]"
    assert_select "[data-testid=dir-filter-clear]"
  end

  test "the fiche renders clickable skill-tag filter buttons" do
    sign_in_portal
    get "/my/directory/#{@alice.id}"
    assert_response :success
    assert_select "button[data-action='my-semisto-directory#toggleSkill'][data-skill=greffe]"
  end

  test "the map payload carries each member normalized skills for pin filtering" do
    @alice.update!(latitude: 50.4674, longitude: 4.8720)
    sign_in_portal
    get "/my/directory"
    json = css_select("script[data-my-semisto-directory-target=mapData]").first.text
    assert_match(/"skills":\[/, json)
    assert_match "permaculture", json
  end

  # ── Fiche modale ───────────────────────────────────────────────────────────────
  test "a member fiche renders with only the filled-in coordinates" do
    sign_in_portal
    get "/my/directory/#{@alice.id}"
    assert_response :success
    assert_select "[data-testid=dir-fiche]"
    assert_select "[data-testid=dir-fiche-city]"
    assert_select "[data-testid=dir-fiche-email]"
    assert_select "[data-testid=dir-fiche-phone]"
    assert_select "[data-testid=dir-fiche-linkedin]"
    assert_match "Alice Martin", response.body

    # Bob : pas de téléphone ni LinkedIn → pastilles absentes.
    get "/my/directory/#{@bob.id}"
    assert_response :success
    assert_select "[data-testid=dir-fiche-email]"
    assert_select "[data-testid=dir-fiche-phone]", false
    assert_select "[data-testid=dir-fiche-linkedin]", false
  end

  test "an opted-out member returns 404 on the fiche (never reachable by URL)" do
    sign_in_portal
    get "/my/directory/#{@hidden.id}"
    assert_response :not_found
    get "/my/directory/999999"
    assert_response :not_found
  end

  test "the fiche lists the member followed activities via AccessibleActivities" do
    activity = create_activity("Taille des fruitiers")
    enroll(activity, @alice)
    sign_in_portal
    get "/my/directory/#{@alice.id}"
    assert_response :success
    assert_select "[data-testid=dir-fiche-activities]"
    assert_match "Taille des fruitiers", response.body
  end

  # Retour Michael 2026-07-11 — la fiche liste les PARTICIPATIONS réelles, pas
  # l'union d'accès : une activité COORDONNÉE (access_contact_ids, sans
  # inscription) est absente de la fiche… mais reste accessible dans /my/academy
  # (l'union d'accès du portail, ISC-267, est intacte).
  test "a coordinated activity is absent from the fiche but stays accessible in academy" do
    followed    = create_activity("Taille des fruitiers")
    coordinated = create_activity("Cursus coordonné")
    enroll(followed, @alice)
    grant_access(coordinated, @alice)

    sign_in_portal(@alice)
    get "/my/directory/#{@alice.id}"
    assert_response :success
    assert_match "Taille des fruitiers", response.body
    assert_no_match "Cursus coordonné", response.body

    # L'accès portail Academy (union complète) reste intact pour ce membre.
    get "/my/academy"
    assert_response :success
    assert_match "Cursus coordonné", response.body
    get "/my/academy/#{coordinated.id}"
    assert_response :success
  end

  # Retour Michael 2026-07-11 — email EN CLAIR : la fiche encadre l'email de
  # commentaires <!--email_off--> pour désactiver l'obfuscation Cloudflare (dont
  # le script de décodage ne se ré-exécute pas dans les Turbo Frames).
  test "the fiche wraps the email in Cloudflare email_off comments" do
    sign_in_portal
    get "/my/directory/#{@alice.id}"
    assert_response :success
    assert_match(/<!--email_off-->.*alice@example\.com.*<!--\/email_off-->/m, response.body)
  end

  test "the fiche shows the empty state when the member follows no activity" do
    sign_in_portal
    get "/my/directory/#{@bob.id}"
    assert_response :success
    assert_select "[data-testid=dir-fiche-no-activities]"
    assert_match I18n.t("my_semisto.directory.member.no_activities"), response.body
  end

  # ── Helpers ─────────────────────────────────────────────────────────────────────
  def create_activity(name)
    Project.create!(hub: @hub, name: name, kind: "academy", creator: @user,
                    academy_status: "confirmed", starts_on: Date.yesterday, ends_on: 10.days.from_now.to_date)
  end

  # Accès My Semisto ACCORDÉ (coordination) via access_contact_ids, SANS inscription.
  def grant_access(activity, member)
    contact = Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
      c.kind = "person"
      c.first_name = member.name.split.first
      c.last_name = member.name.split.last
      c.email = member.email
    end
    activity.update!(access_contact_ids: (activity.access_contact_ids | [ contact.id ]))
  end

  def enroll(activity, member)
    list = (activity.tools.find_by(kind: "participant_list") ||
            activity.install_tool!(kind: "participant_list", name: "Participants", creator: @user)).root_recording
    contact = Contact.find_or_create_by!(hub: activity.hub, member: member) do |c|
      c.kind = "person"
      c.first_name = member.name.split.first
      c.last_name = member.name.split.last
      c.email = member.email
    end
    Recording.compose!(bucket: activity, creator: @user, parent: list,
                       recordable: Participant.new(contact: contact, status: "registered"), title: contact.display_name)
  end
end
