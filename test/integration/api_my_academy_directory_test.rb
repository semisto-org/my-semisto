require "test_helper"

# v2 : l'onglet « Annuaire » de l'Academy (`/api/v1/my/academy/directory/…`),
# pour les écrans React `/app/academy/directory/…`. Les mêmes lectures que les
# écrans v1 (participants, people/trainers, people/venues, contacts), la même
# garde (le grant `academio` dans le hub courant), les mêmes champs d'une
# personne et rien d'un autre hub.
class ApiMyAcademyDirectoryTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    InterfaceGrant.find_or_create_by!(user: @me, hub: @hub, interface: "academio") { |g| g.granted_by = @me }
    sign_in_as @me
    post switch_hub_path(@hub)

    @academy = @hub.tags.find_or_create_by!(name: "academy")
    @venue_tag = @hub.tags.find_or_create_by!(name: "lieu de formation")
    @venue = @hub.training_locations.create!(name: "Ferme d'Ahinvaux")
    @type = @hub.training_types.create!(name: "Taille", color: "#EF4444")

    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org", phone: "0470 00 00 00",
                                 street: "Rue des Tilleuls 1", notes: "Note privée")
    @christophe = @hub.contacts.create!(kind: "person", first_name: "Christophe", last_name: "Exemple")

    @focus = session!("Focus forêt comestible", starts_on: 20.days.from_now.to_date)
    @former = session!("Taille d'hiver", starts_on: 200.days.ago.to_date)
    @former.update!(status: "archived")
  end

  def session!(name, starts_on:, hub: @hub, membre: true)
    project = Project.create!(hub: hub, name: name, kind: "academy", creator: @me, training_location: (hub == @hub ? @venue : nil),
                             training_type: (hub == @hub ? @type : nil), starts_on: starts_on, ends_on: starts_on, access: "invite_only")
    project.project_memberships.create!(user: @me) if membre
    project.participant_list_root(creator: @me)
    project
  end

  # Une session que seules ses SÉANCES datent : la fiche n'a ni `starts_on` ni `ends_on`
  # (le formulaire ne les remplit plus). Les dates viennent du calendrier du projet.
  def session_by_class_sessions!(name, du, to, membre: true)
    project = Project.create!(hub: @hub, name: name, kind: "academy", academy_status: "planned", registration_mode: "closed",
                             creator: @me, access: "invite_only")
    project.project_memberships.create!(user: @me) if membre
    project.participant_list_root(creator: @me)
    calendar = project.install_tool!(kind: "schedule", name: "Calendrier", creator: @me).root_recording
    Recording.compose!(bucket: project, creator: @me, parent: calendar,
                       recordable: ScheduleEntry.new(starts_at: du.in_time_zone.change(hour: 9), ends_at: to.in_time_zone.change(hour: 17)),
                       title: "Séance")
    project
  end

  def register!(project, contact, statut: "registered", prix: nil)
    root = project.training_root
    category = prix && Recording.compose!(bucket: project, creator: @me, parent: root,
                                           recordable: ParticipantCategory.new(label: "Adulte", price_cents: prix)).recordable
    Recording.compose!(bucket: project, creator: @me, parent: root,
                       recordable: Participant.new(contact: contact, participant_category: category, status: statut, source: "manual"),
                       title: contact.display_name).recordable
  end

  def read(view, params = {})
    get "/api/v1/my/academy/directory/#{view}", params: params
    assert_response :success
    JSON.parse(response.body).fetch("academy_directory")
  end

  test "participant·es : une ligne par personne, activités, solde dû, et les seuls champs de la v1" do
    registration = register!(@focus, @lea, prix: 9000)
    registration.payments.create!(amount_cents: 3000, status: "paid", kind: "deposit")
    register!(@former, @lea, statut: "confirmed")
    register!(@focus, @christophe, statut: "cancelled")

    a = read(:participants)
    assert_equal 1, a["total"]
    lea = a["personnes"].sole
    assert_equal({ "id" => @lea.id, "nom" => "Léa EXEMPLE", "initiales" => "LE", "organisation" => false,
                   "ligne" => "lea@exemple.org", "url" => "/app/academy/contacts/#{@lea.id}" }, lea["contact"])
    assert_equal 6000, lea["solde_du_cents"]
    assert_equal [ "Focus forêt comestible" ], lea["activites"].map { |x| x["nom"] }, "l'archivée n'est pas une activité active, comme en v1"
    assert_equal false, lea["membre_asbl"]
    assert_nil lea["derniere_visite"]
    assert_equal %w[activites activites_en_plus contact derniere_visite membre_asbl retours solde_du_cents], lea.keys.sort
    refute_includes response.body, "Rue des Tilleuls"
    refute_includes response.body, "Note privée"
    refute_includes response.body, "0470", "le téléphone ne sort que sans e-mail, comme la ligne secondaire v1"

    assert_equal [ "Taille" ], a["filtres"]["types"].map { |t| t["nom"] }
    assert_equal [ "Focus forêt comestible" ], a["filtres"]["sessions"].map { |s| s["nom"] }
    assert_equal %w[participants facilitators venues directory], a["sous_onglets"].map { |o| o["cle"] }
    assert_equal "/app/academy/directory", a["onglets"].find { |o| o["cle"] == "contacts" }["url"]
  end

  test "participant·es : filtres par session, par type et recherche" do
    other = session!("Greffe", starts_on: 40.days.from_now.to_date)
    register!(@focus, @lea)
    register!(other, @christophe)

    assert_equal [ "Christophe EXEMPLE" ], read(:participants, session_id: other.id)["personnes"].map { |p| p["contact"]["nom"] }
    assert_equal other.id, read(:participants, session_id: other.id)["filtres"]["session_id"]
    assert_equal [ "Christophe EXEMPLE", "Léa EXEMPLE" ], read(:participants, type_id: @type.id)["personnes"].map { |p| p["contact"]["nom"] }
    assert_equal [ "Léa EXEMPLE" ], read(:participants, q: "lea@exemple")["personnes"].map { |p| p["contact"]["nom"] }
  end

  # Le cursus annulé, acomptes remboursés : ses inscrit·es « devaient » encore le prix plein. Une session annulée n'attend rien.
  test "participant·es : une session annulée ne laisse aucun solde dû" do
    register!(@focus, @lea, prix: 9000).payments.create!(amount_cents: 3000, status: "paid", kind: "deposit")
    register!(@former, @lea, statut: "confirmed")
    assert_equal 6000, read(:participants)["personnes"].sole["solde_du_cents"]

    @focus.update!(academy_status: "cancelled")
    assert_equal 0, read(:participants)["personnes"].sole["solde_du_cents"]
  end

  test "membre de l'ASBL et dernière visite : par le membre relié ou par l'e-mail" do
    register!(@focus, @lea)
    member = Member.for_email!("lea@exemple.org", name: "Léa Exemple")
    @hub.member_enrollments.create!(member: member, membership_type: "adherent", joined_on: Date.current)
    member.update_column(:last_seen_at, Time.zone.local(2026, 9, 14, 10))

    lea = read(:participants)["personnes"].sole
    assert lea["membre_asbl"]
    assert_equal "2026-09-14", lea["derniere_visite"]
  end

  test "formateur·rices : prochaine session, sessions animées, types" do
    @focus.update!(facilitator_ids: [ @christophe.id ])
    @former.update!(facilitator_ids: [ @christophe.id ])

    a = read(:trainers)
    assert_equal 1, a["total"]
    christophe = a["personnes"].sole
    assert_equal "Focus forêt comestible", christophe["prochaine"]["nom"]
    assert_equal [ 1, 1 ], [ christophe["a_venir"], christophe["passees"] ]
    assert_equal [ { "id" => @type.id, "nom" => "Taille", "couleur" => "#EF4444" } ], christophe["types"]
    assert_equal "/app/academy/contacts/new?role=facilitator", a["actions"]["ajouter"]
  end

  test "une session datée seulement par ses séances : prochaine des formateur·rices, filtre des participant·es" do
    du = Date.current + 90
    to = du + 4
    class_sessions = session_by_class_sessions!("Focus par séances", du, to)
    solene = @hub.contacts.create!(kind: "person", first_name: "Solène", last_name: "Exemple")
    class_sessions.update!(training_location: @venue, facilitator_ids: [ solene.id ])
    @focus.update!(training_location: nil)
    register!(class_sessions, @lea)

    facilitator = read(:trainers)["personnes"].sole
    assert_equal [ "Focus par séances", du.iso8601, to.iso8601 ], facilitator["prochaine"].values_at("nom", "du", "au")

    filter = read(:participants)["filtres"]["sessions"].find { |s| s["id"] == class_sessions.id }
    assert_equal du.iso8601, filter["du"], "le filtre de session affiche la date des séances"
  end

  test "réseau : les contacts étiquetés academy, filtre par étiquette, et la recherche hors annuaire" do
    @lea.tags = [ @academy, @venue_tag ]
    closed = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme du Bois")
    closed.tags = [ @academy ]
    @lea.recording.comment!(creator: @me, body: "Disponible en mars", mentioned: [])

    a = read(:network)
    assert_equal [ "Ferme du Bois", "Léa EXEMPLE" ], a["contacts"].map { |c| c["contact"]["nom"] }
    lea = a["contacts"].find { |c| c["contact"]["id"] == @lea.id }
    assert_equal [ "lieu de formation" ], lea["labels"], "academy n'est pas une étiquette affichée"
    assert_equal 1, lea["commentaires"]
    assert_equal [ "lieu de formation" ], a["filtres"]["labels"].map { |t| t["nom"] }
    assert_nil a["outside_directory"]

    assert_equal [ "Léa EXEMPLE" ], read(:network, tag_id: @venue_tag.id)["contacts"].map { |c| c["contact"]["nom"] }

    searched = read(:network, q: "Christophe")
    assert_empty searched["contacts"]
    other = searched["outside_directory"]
    assert_equal 1, other["total"]
    assert_equal "Christophe EXEMPLE", other["contacts"].sole["nom"]
    assert_equal "/app/academy/contacts/new?q=Christophe", other["create_url"]
  end

  # `Contact.complete_search` : la même recherche que la v1 (notes, étiquettes, sans accents,
  # numéro de téléphone quelle que soit la saisie, e-mail), toujours bornée au hub.
  test "réseau : la recherche lit notes et étiquettes sans accents, le téléphone quelle que soit la saisie, l'e-mail, et ne sort jamais du hub" do
    closed = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme du Bois", notes: "Grange chauffée, 30 places")
    closed.tags = [ @academy, @venue_tag ]
    @christophe.update!(phone: "0475/12.34.56", email: "christophe@ailleurs.exemple.be")

    assert_equal [ "Ferme du Bois" ], read(:network, q: "grange chauffee")["contacts"].map { |c| c["contact"]["nom"] }, "notes, sans accents"
    assert_equal [ "Ferme du Bois" ], read(:network, q: "lieu de formation")["contacts"].map { |c| c["contact"]["nom"] }, "étiquettes"

    [ "+32 475 12 34 56", "0475 123 456", "12 34 56", "christophe@ailleurs" ].each do |keystroke|
      found = read(:network, q: keystroke)["outside_directory"]["contacts"].map { |c| c["nom"] }
      assert_includes found, "Christophe EXEMPLE", "« #{keystroke} » devrait trouver Christophe"
    end

    hubs(:catalunya).contacts.create!(kind: "person", first_name: "Christophe", last_name: "Lointain")
    names = read(:network, q: "christophe")["outside_directory"]["contacts"].map { |c| c["nom"] }
    assert_equal [ "Christophe EXEMPLE" ], names, "un contact d'un autre hub n'est jamais trouvé"
  end

  test "ajouter au réseau : le contact reçoit l'étiquette academy ; un contact d'un autre hub : 404" do
    post "/api/v1/my/academy/directory/network/#{@christophe.id}/add", headers: { "Origin" => "http://www.example.com" }
    assert_response :success
    assert_includes JSON.parse(response.body)["message"], "Christophe EXEMPLE"
    assert_includes read(:network)["contacts"].map { |c| c["contact"]["id"] }, @christophe.id

    elsewhere = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Jordi", last_name: "Exemple")
    post "/api/v1/my/academy/directory/network/#{elsewhere.id}/add", headers: { "Origin" => "http://www.example.com" }
    assert_response :not_found
    refute elsewhere.reload.tags.any?
  end

  test "ajouter au réseau sans la même origine : refusé" do
    post "/api/v1/my/academy/directory/network/#{@christophe.id}/add"
    assert_response :forbidden
    refute @christophe.reload.tags.any?
  end

  test "sans le grant academio dans ce hub : 403 partout, rien ne sort" do
    register!(@focus, @lea)
    InterfaceGrant.where(user: @me, hub: @hub, interface: "academio").delete_all
    InterfaceGrant.find_or_create_by!(user: @me, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @me }
    %w[participants trainers venues network].each do |view|
      get "/api/v1/my/academy/directory/#{view}"
      assert_response :forbidden
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
      refute_includes response.body, "Léa"
    end
    post "/api/v1/my/academy/directory/network/#{@christophe.id}/add", headers: { "Origin" => "http://www.example.com" }
    assert_response :forbidden
  end

  test "un jeton sans le scope academio : 403, même avec le grant" do
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[projecto])
    get "/api/v1/my/academy/directory/participants", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end

  test "isolation : rien d'un autre hub, et une session fermée dont je ne suis pas membre ne compte pas" do
    catalunya = hubs(:catalunya)
    Membership.find_or_create_by!(user: @me, hub: catalunya) { |m| m.role = "admin" }
    jordi = catalunya.contacts.create!(kind: "person", first_name: "Jordi", last_name: "Exemple")
    jordi.tags = [ catalunya.tags.find_or_create_by!(name: "academy") ]
    poda = Current.set(user: @me, hub: catalunya) { session!("Poda catalana", starts_on: 10.days.from_now.to_date, hub: catalunya) }
    Current.set(user: @me, hub: catalunya) { register!(poda, jordi) }
    catalunya.training_locations.create!(name: "Masia")

    closed = session!("Session fermée", starts_on: 30.days.from_now.to_date, membre: false)
    closed.project_memberships.create!(user: users(:two))
    register!(closed, @christophe)
    closed.update!(facilitator_ids: [ @lea.id ])
    memberships(:one_wallonie).update_column(:role, "member")

    assert_empty read(:participants)["personnes"]
    assert_empty read(:trainers)["personnes"]
    assert_empty read(:network)["contacts"]
    assert_equal 0, read(:network, q: "Jordi")["outside_directory"]["total"]
  end
end
