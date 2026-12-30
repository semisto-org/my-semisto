require "test_helper"

# v2 : l'onglet « Annuaire » de l'Academy (`/api/v1/my/academy/directory/…`),
# pour les écrans React `/app/academy/directory/…`. Les mêmes lectures que les
# écrans v1 (participants, people/trainers, people/venues, contacts), la même
# garde (le grant `academio` dans le hub courant), les mêmes champs d'une
# personne et rien d'un autre hub.
class ApiMyAcademyAnnuaireTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    InterfaceGrant.find_or_create_by!(user: @moi, hub: @hub, interface: "academio") { |g| g.granted_by = @moi }
    sign_in_as @moi
    post switch_hub_path(@hub)

    @academy = @hub.tags.find_or_create_by!(name: "academy")
    @lieu_tag = @hub.tags.find_or_create_by!(name: "lieu de formation")
    @lieu = @hub.training_locations.create!(name: "Ferme d'Ahinvaux")
    @type = @hub.training_types.create!(name: "Taille", color: "#EF4444")

    @lea = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Exemple", email: "lea@exemple.org", phone: "0470 00 00 00",
                                 street: "Rue des Tilleuls 1", notes: "Note privée")
    @christophe = @hub.contacts.create!(kind: "person", first_name: "Christophe", last_name: "Exemple")

    @focus = session!("Focus forêt comestible", starts_on: 20.days.from_now.to_date)
    @ancienne = session!("Taille d'hiver", starts_on: 200.days.ago.to_date)
    @ancienne.update!(status: "archived")
  end

  def session!(nom, starts_on:, hub: @hub, membre: true)
    projet = Project.create!(hub: hub, name: nom, kind: "academy", creator: @moi, training_location: (hub == @hub ? @lieu : nil),
                             training_type: (hub == @hub ? @type : nil), starts_on: starts_on, ends_on: starts_on, access: "invite_only")
    projet.project_memberships.create!(user: @moi) if membre
    projet.participant_list_root(creator: @moi)
    projet
  end

  # Une session que seules ses SÉANCES datent : la fiche n'a ni `starts_on` ni `ends_on`
  # (le formulaire ne les remplit plus). Les dates viennent du calendrier du projet.
  def session_par_seances!(nom, du, au, membre: true)
    projet = Project.create!(hub: @hub, name: nom, kind: "academy", academy_status: "planned", registration_mode: "closed",
                             creator: @moi, access: "invite_only")
    projet.project_memberships.create!(user: @moi) if membre
    projet.participant_list_root(creator: @moi)
    calendrier = projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @moi).root_recording
    Recording.compose!(bucket: projet, creator: @moi, parent: calendrier,
                       recordable: ScheduleEntry.new(starts_at: du.in_time_zone.change(hour: 9), ends_at: au.in_time_zone.change(hour: 17)),
                       title: "Séance")
    projet
  end

  def inscrire!(projet, contact, statut: "registered", prix: nil)
    racine = projet.training_root
    categorie = prix && Recording.compose!(bucket: projet, creator: @moi, parent: racine,
                                           recordable: ParticipantCategory.new(label: "Adulte", price_cents: prix)).recordable
    Recording.compose!(bucket: projet, creator: @moi, parent: racine,
                       recordable: Participant.new(contact: contact, participant_category: categorie, status: statut, source: "manual"),
                       title: contact.display_name).recordable
  end

  def lire(vue, params = {})
    get "/api/v1/my/academy/directory/#{vue}", params: params
    assert_response :success
    JSON.parse(response.body).fetch("academy_annuaire")
  end

  test "participant·es : une ligne par personne, activités, solde dû, et les seuls champs de la v1" do
    inscription = inscrire!(@focus, @lea, prix: 9000)
    inscription.payments.create!(amount_cents: 3000, status: "paid", kind: "deposit")
    inscrire!(@ancienne, @lea, statut: "confirmed")
    inscrire!(@focus, @christophe, statut: "cancelled")

    a = lire(:participants)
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
    autre = session!("Greffe", starts_on: 40.days.from_now.to_date)
    inscrire!(@focus, @lea)
    inscrire!(autre, @christophe)

    assert_equal [ "Christophe EXEMPLE" ], lire(:participants, session_id: autre.id)["personnes"].map { |p| p["contact"]["nom"] }
    assert_equal autre.id, lire(:participants, session_id: autre.id)["filtres"]["session_id"]
    assert_equal [ "Christophe EXEMPLE", "Léa EXEMPLE" ], lire(:participants, type_id: @type.id)["personnes"].map { |p| p["contact"]["nom"] }
    assert_equal [ "Léa EXEMPLE" ], lire(:participants, q: "lea@exemple")["personnes"].map { |p| p["contact"]["nom"] }
  end

  # Le cursus annulé, acomptes remboursés : ses inscrit·es « devaient » encore le prix plein. Une session annulée n'attend rien.
  test "participant·es : une session annulée ne laisse aucun solde dû" do
    inscrire!(@focus, @lea, prix: 9000).payments.create!(amount_cents: 3000, status: "paid", kind: "deposit")
    inscrire!(@ancienne, @lea, statut: "confirmed")
    assert_equal 6000, lire(:participants)["personnes"].sole["solde_du_cents"]

    @focus.update!(academy_status: "cancelled")
    assert_equal 0, lire(:participants)["personnes"].sole["solde_du_cents"]
  end

  test "membre de l'ASBL et dernière visite : par le membre relié ou par l'e-mail" do
    inscrire!(@focus, @lea)
    membre = Member.for_email!("lea@exemple.org", name: "Léa Exemple")
    @hub.member_enrollments.create!(member: membre, membership_type: "adherent", joined_on: Date.current)
    membre.update_column(:last_seen_at, Time.zone.local(2026, 9, 14, 10))

    lea = lire(:participants)["personnes"].sole
    assert lea["membre_asbl"]
    assert_equal "2026-09-14", lea["derniere_visite"]
  end

  test "formateur·rices : prochaine session, sessions animées, types" do
    @focus.update!(facilitator_ids: [ @christophe.id ])
    @ancienne.update!(facilitator_ids: [ @christophe.id ])

    a = lire(:trainers)
    assert_equal 1, a["total"]
    christophe = a["personnes"].sole
    assert_equal "Focus forêt comestible", christophe["prochaine"]["nom"]
    assert_equal [ 1, 1 ], [ christophe["a_venir"], christophe["passees"] ]
    assert_equal [ { "id" => @type.id, "nom" => "Taille", "couleur" => "#EF4444" } ], christophe["types"]
    assert_equal "/app/academy/contacts/new?role=facilitator", a["actions"]["ajouter"]
  end

  test "lieux : sessions à venir et passées, fiche du lieu et ajout dans Réglages › Lieux (v2)" do
    a = lire(:venues)
    lieu = a["lieux"].sole
    assert_equal "Ferme d'Ahinvaux", lieu["nom"]
    assert_equal "Focus forêt comestible", lieu["prochaine"]["nom"]
    assert_equal [ 1, 1 ], [ lieu["a_venir"], lieu["passees"] ]
    assert_equal "/app/academy/settings/venues/#{@lieu.id}", lieu["fiche_url"]
    assert_equal "/app/academy/settings/venues?new=1", a["actions"]["ajouter"]
  end

  test "une session datée seulement par ses séances : prochaine des formateur·rices et des lieux, filtre des participant·es" do
    du = Date.current + 90
    au = du + 4
    seances = session_par_seances!("Focus par séances", du, au)
    solene = @hub.contacts.create!(kind: "person", first_name: "Solène", last_name: "Exemple")
    seances.update!(training_location: @lieu, facilitator_ids: [ solene.id ])
    @focus.update!(training_location: nil)
    inscrire!(seances, @lea)

    animatrice = lire(:trainers)["personnes"].sole
    assert_equal [ "Focus par séances", du.iso8601, au.iso8601 ], animatrice["prochaine"].values_at("nom", "du", "au")

    lieu = lire(:venues)["lieux"].sole
    assert_equal [ "Focus par séances", du.iso8601, au.iso8601 ], lieu["prochaine"].values_at("nom", "du", "au")

    filtre = lire(:participants)["filtres"]["sessions"].find { |s| s["id"] == seances.id }
    assert_equal du.iso8601, filtre["du"], "le filtre de session affiche la date des séances"
  end

  test "réseau : les contacts étiquetés academy, filtre par étiquette, et la recherche hors annuaire" do
    @lea.tags = [ @academy, @lieu_tag ]
    ferme = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme du Bois")
    ferme.tags = [ @academy ]
    @lea.recording.comment!(creator: @moi, body: "Disponible en mars", mentioned: [])

    a = lire(:network)
    assert_equal [ "Ferme du Bois", "Léa EXEMPLE" ], a["contacts"].map { |c| c["contact"]["nom"] }
    lea = a["contacts"].find { |c| c["contact"]["id"] == @lea.id }
    assert_equal [ "lieu de formation" ], lea["etiquettes"], "academy n'est pas une étiquette affichée"
    assert_equal 1, lea["commentaires"]
    assert_equal [ "lieu de formation" ], a["filtres"]["etiquettes"].map { |t| t["nom"] }
    assert_nil a["hors_annuaire"]

    assert_equal [ "Léa EXEMPLE" ], lire(:network, tag_id: @lieu_tag.id)["contacts"].map { |c| c["contact"]["nom"] }

    cherche = lire(:network, q: "Christophe")
    assert_empty cherche["contacts"]
    autre = cherche["hors_annuaire"]
    assert_equal 1, autre["total"]
    assert_equal "Christophe EXEMPLE", autre["contacts"].sole["nom"]
    assert_equal "/app/academy/contacts/new?q=Christophe", autre["creer_url"]
  end

  # `Contact.recherche_complete` : la même recherche que la v1 (notes, étiquettes, sans accents,
  # numéro de téléphone quelle que soit la saisie, e-mail), toujours bornée au hub.
  test "réseau : la recherche lit notes et étiquettes sans accents, le téléphone quelle que soit la saisie, l'e-mail, et ne sort jamais du hub" do
    ferme = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme du Bois", notes: "Grange chauffée, 30 places")
    ferme.tags = [ @academy, @lieu_tag ]
    @christophe.update!(phone: "0475/12.34.56", email: "christophe@ailleurs.exemple.be")

    assert_equal [ "Ferme du Bois" ], lire(:network, q: "grange chauffee")["contacts"].map { |c| c["contact"]["nom"] }, "notes, sans accents"
    assert_equal [ "Ferme du Bois" ], lire(:network, q: "lieu de formation")["contacts"].map { |c| c["contact"]["nom"] }, "étiquettes"

    [ "+32 475 12 34 56", "0475 123 456", "12 34 56", "christophe@ailleurs" ].each do |frappe|
      trouves = lire(:network, q: frappe)["hors_annuaire"]["contacts"].map { |c| c["nom"] }
      assert_includes trouves, "Christophe EXEMPLE", "« #{frappe} » devrait trouver Christophe"
    end

    hubs(:catalunya).contacts.create!(kind: "person", first_name: "Christophe", last_name: "Lointain")
    noms = lire(:network, q: "christophe")["hors_annuaire"]["contacts"].map { |c| c["nom"] }
    assert_equal [ "Christophe EXEMPLE" ], noms, "un contact d'un autre hub n'est jamais trouvé"
  end

  test "ajouter au réseau : le contact reçoit l'étiquette academy ; un contact d'un autre hub : 404" do
    post "/api/v1/my/academy/directory/network/#{@christophe.id}/add", headers: { "Origin" => "http://www.example.com" }
    assert_response :success
    assert_includes JSON.parse(response.body)["message"], "Christophe EXEMPLE"
    assert_includes lire(:network)["contacts"].map { |c| c["contact"]["id"] }, @christophe.id

    ailleurs = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Jordi", last_name: "Exemple")
    post "/api/v1/my/academy/directory/network/#{ailleurs.id}/add", headers: { "Origin" => "http://www.example.com" }
    assert_response :not_found
    refute ailleurs.reload.tags.any?
  end

  test "ajouter au réseau sans la même origine : refusé" do
    post "/api/v1/my/academy/directory/network/#{@christophe.id}/add"
    assert_response :forbidden
    refute @christophe.reload.tags.any?
  end

  test "sans le grant academio dans ce hub : 403 partout, rien ne sort" do
    inscrire!(@focus, @lea)
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    InterfaceGrant.find_or_create_by!(user: @moi, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @moi }
    %w[participants trainers venues network].each do |vue|
      get "/api/v1/my/academy/directory/#{vue}"
      assert_response :forbidden
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
      refute_includes response.body, "Léa"
    end
    post "/api/v1/my/academy/directory/network/#{@christophe.id}/add", headers: { "Origin" => "http://www.example.com" }
    assert_response :forbidden
  end

  test "un jeton sans le scope academio : 403, même avec le grant" do
    token = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[projecto])
    get "/api/v1/my/academy/directory/participants", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end

  test "isolation : rien d'un autre hub, et une session fermée dont je ne suis pas membre ne compte pas" do
    catalunya = hubs(:catalunya)
    Membership.find_or_create_by!(user: @moi, hub: catalunya) { |m| m.role = "admin" }
    jordi = catalunya.contacts.create!(kind: "person", first_name: "Jordi", last_name: "Exemple")
    jordi.tags = [ catalunya.tags.find_or_create_by!(name: "academy") ]
    poda = Current.set(user: @moi, hub: catalunya) { session!("Poda catalana", starts_on: 10.days.from_now.to_date, hub: catalunya) }
    Current.set(user: @moi, hub: catalunya) { inscrire!(poda, jordi) }
    catalunya.training_locations.create!(name: "Masia")

    fermee = session!("Session fermée", starts_on: 30.days.from_now.to_date, membre: false)
    fermee.project_memberships.create!(user: users(:two))
    inscrire!(fermee, @christophe)
    fermee.update!(facilitator_ids: [ @lea.id ])
    memberships(:one_wallonie).update_column(:role, "member")

    assert_empty lire(:participants)["personnes"]
    assert_empty lire(:trainers)["personnes"]
    assert_equal [ "Ferme d'Ahinvaux" ], lire(:venues)["lieux"].map { |l| l["nom"] }
    assert_equal [ 1, 1 ], lire(:venues)["lieux"].sole.values_at("a_venir", "passees")
    assert_empty lire(:network)["contacts"]
    assert_equal 0, lire(:network, q: "Jordi")["hors_annuaire"]["total"]
  end
end
