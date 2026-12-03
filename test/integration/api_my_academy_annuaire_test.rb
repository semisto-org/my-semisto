require "test_helper"

# v2 : l'onglet « Annuaire » de l'Academy (`/api/v1/my/academy/annuaire/…`),
# pour les écrans React `/app/academy/annuaire/…`. Les mêmes lectures que les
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

  def inscrire!(projet, contact, statut: "registered", prix: nil)
    racine = projet.training_root
    categorie = prix && Recording.compose!(bucket: projet, creator: @moi, parent: racine,
                                           recordable: ParticipantCategory.new(label: "Adulte", price_cents: prix)).recordable
    Recording.compose!(bucket: projet, creator: @moi, parent: racine,
                       recordable: Participant.new(contact: contact, participant_category: categorie, status: statut, source: "manual"),
                       title: contact.display_name).recordable
  end

  def lire(vue, params = {})
    get "/api/v1/my/academy/annuaire/#{vue}", params: params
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
    assert_equal "/app/academy/annuaire", a["onglets"].find { |o| o["cle"] == "contacts" }["url"]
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

    a = lire(:formateurs)
    assert_equal 1, a["total"]
    christophe = a["personnes"].sole
    assert_equal "Focus forêt comestible", christophe["prochaine"]["nom"]
    assert_equal [ 1, 1 ], [ christophe["a_venir"], christophe["passees"] ]
    assert_equal [ { "id" => @type.id, "nom" => "Taille", "couleur" => "#EF4444" } ], christophe["types"]
    assert_equal "/app/academy/contacts/new?role=facilitator", a["actions"]["ajouter"]
  end

  test "lieux : sessions à venir et passées, fiche du lieu et ajout dans Réglages › Lieux (v2)" do
    a = lire(:lieux)
    lieu = a["lieux"].sole
    assert_equal "Ferme d'Ahinvaux", lieu["nom"]
    assert_equal "Focus forêt comestible", lieu["prochaine"]["nom"]
    assert_equal [ 1, 1 ], [ lieu["a_venir"], lieu["passees"] ]
    assert_equal "/app/academy/reglages/lieux/#{@lieu.id}", lieu["fiche_url"]
    assert_equal "/app/academy/reglages/lieux?new=1", a["actions"]["ajouter"]
  end

  test "réseau : les contacts étiquetés academy, filtre par étiquette, et la recherche hors annuaire" do
    @lea.tags = [ @academy, @lieu_tag ]
    ferme = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme du Bois")
    ferme.tags = [ @academy ]
    @lea.recording.comment!(creator: @moi, body: "Disponible en mars", mentioned: [])

    a = lire(:reseau)
    assert_equal [ "Ferme du Bois", "Léa EXEMPLE" ], a["contacts"].map { |c| c["contact"]["nom"] }
    lea = a["contacts"].find { |c| c["contact"]["id"] == @lea.id }
    assert_equal [ "lieu de formation" ], lea["etiquettes"], "academy n'est pas une étiquette affichée"
    assert_equal 1, lea["commentaires"]
    assert_equal [ "lieu de formation" ], a["filtres"]["etiquettes"].map { |t| t["nom"] }
    assert_nil a["hors_annuaire"]

    assert_equal [ "Léa EXEMPLE" ], lire(:reseau, tag_id: @lieu_tag.id)["contacts"].map { |c| c["contact"]["nom"] }

    cherche = lire(:reseau, q: "Christophe")
    assert_empty cherche["contacts"]
    autre = cherche["hors_annuaire"]
    assert_equal 1, autre["total"]
    assert_equal "Christophe EXEMPLE", autre["contacts"].sole["nom"]
    assert_equal "/app/academy/contacts/new?q=Christophe", autre["creer_url"]
  end

  test "ajouter au réseau : le contact reçoit l'étiquette academy ; un contact d'un autre hub : 404" do
    post "/api/v1/my/academy/annuaire/reseau/#{@christophe.id}/ajouter", headers: { "Origin" => "http://www.example.com" }
    assert_response :success
    assert_includes JSON.parse(response.body)["message"], "Christophe EXEMPLE"
    assert_includes lire(:reseau)["contacts"].map { |c| c["contact"]["id"] }, @christophe.id

    ailleurs = hubs(:catalunya).contacts.create!(kind: "person", first_name: "Jordi", last_name: "Exemple")
    post "/api/v1/my/academy/annuaire/reseau/#{ailleurs.id}/ajouter", headers: { "Origin" => "http://www.example.com" }
    assert_response :not_found
    refute ailleurs.reload.tags.any?
  end

  test "ajouter au réseau sans la même origine : refusé" do
    post "/api/v1/my/academy/annuaire/reseau/#{@christophe.id}/ajouter"
    assert_response :forbidden
    refute @christophe.reload.tags.any?
  end

  test "sans le grant academio dans ce hub : 403 partout, rien ne sort" do
    inscrire!(@focus, @lea)
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "academio").delete_all
    InterfaceGrant.find_or_create_by!(user: @moi, hub: hubs(:catalunya), interface: "academio") { |g| g.granted_by = @moi }
    %w[participants formateurs lieux reseau].each do |vue|
      get "/api/v1/my/academy/annuaire/#{vue}"
      assert_response :forbidden
      assert_equal "insufficient_scope", JSON.parse(response.body).dig("error", "code")
      refute_includes response.body, "Léa"
    end
    post "/api/v1/my/academy/annuaire/reseau/#{@christophe.id}/ajouter", headers: { "Origin" => "http://www.example.com" }
    assert_response :forbidden
  end

  test "un jeton sans le scope academio : 403, même avec le grant" do
    token = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[projecto])
    get "/api/v1/my/academy/annuaire/participants", headers: { "Authorization" => "Bearer #{token.raw_token}" }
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
    assert_empty lire(:formateurs)["personnes"]
    assert_equal [ "Ferme d'Ahinvaux" ], lire(:lieux)["lieux"].map { |l| l["nom"] }
    assert_equal [ 1, 1 ], lire(:lieux)["lieux"].sole.values_at("a_venir", "passees")
    assert_empty lire(:reseau)["contacts"]
    assert_equal 0, lire(:reseau, q: "Jordi")["hors_annuaire"]["total"]
  end
end
