require "test_helper"

# v2 (C3) : les doublons et la fusion de contacts, pour les écrans React
# `/app/contacts/duplicates` et `/app/contacts/merge`.
#
#   GET  /api/v1/my/contacts/doublons   les groupes (`ContactDoublons`)
#   GET  /api/v1/my/contacts/fusion     le choix, puis la comparaison
#   POST /api/v1/my/contacts/fusion     une fiche gardée absorbe les autres
#
# La garde est celle de la v1 (la lentille Contacto du hub), une fiche d'un
# autre hub est introuvable (404), et la fusion ne perd rien : ce que portait
# la fiche absorbée se retrouve sur la fiche gardée.
class ApiMyContactsFusionTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)    # admin du hub
    @autre = users(:two)  # membre du hub, avec la lentille
    [ @moi, @autre ].each { |u| InterfaceGrant.find_or_create_by!(user: u, hub: @hub, interface: "contacto") { |g| g.granted_by = @moi } }
    connecter(@moi)
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def personne!(prenom, nom, hub: @hub, **attrs)
    hub.contacts.create!(kind: "person", first_name: prenom, last_name: nom, **attrs)
  end

  def fusionner(garder, absorber)
    post "/api/v1/my/contacts/fusion", params: { garder_id: garder, absorber_ids: Array(absorber) }, as: :json, headers: ORIGINE
    JSON.parse(response.body) if response.body.present?
  end

  test "sans la lentille contacto : 403 en lecture comme en écriture, rien n'est fusionné" do
    a = personne!("Alice", "Exemple", email: "alice@exemple.org")
    b = personne!("Alice", "Exemple")
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "contacto").destroy_all
    get "/api/v1/my/contacts/doublons"
    assert_response :forbidden
    get "/api/v1/my/contacts/fusion"
    assert_response :forbidden
    fusionner(a.id, b.id)
    assert_response :forbidden
    assert Contact.exists?(b.id)
  end

  test "un jeton sans la portée contacto est refusé" do
    token = ApiToken.create!(user: @moi, hub: @hub, name: "test", scopes: %w[academio])
    get "/api/v1/my/contacts/doublons", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end

  test "les groupes sont ceux de la v1 : raisons, fiche proposée, ce que chaque fiche porte, rien d'un autre hub" do
    a = personne!("Alice", "Exemple", email: "alice@exemple.org")
    b = personne!("Exemple", "Alice", phone: "+32 470 12 34 56")
    Participant.create!(contact: b)
    personne!("Alice", "Exemple", hub: hubs(:catalunya))
    personne!("Bruno", "Seul")

    get "/api/v1/my/contacts/doublons"
    assert_response :success
    d = JSON.parse(response.body).fetch("contacts_doublons")
    assert_equal 1, d["total"]
    g = d["groupes"].first
    assert_equal "person", g["type"]
    assert_equal [ { "cle" => "nom", "libelle" => "même nom" } ], g["raisons"]
    assert_equal [ a.id, b.id ], g["fiches"].map { |f| f["id"] }
    assert_equal b.id, g["proposee_id"], "la fiche qui porte le plus est proposée, comme en v1"
    fb = g["fiches"].find { |f| f["id"] == b.id }
    assert_equal [ "1 inscription" ], fb["porte"]
    assert_equal "/contacto/contacts/#{b.id}", fb["url"]
    assert_equal "+32 470 12 34 56", fb["telephone"]
  end

  test "un membre du hub avec la lentille voit et fusionne, comme en v1" do
    a = personne!("Alice", "Exemple", email: "alice@exemple.org")
    b = personne!("Alice", "Exemple")
    connecter(@autre)
    r = fusionner(a.id, b.id)
    assert_response :success
    assert_equal "1 fiche fusionnée dans « Alice EXEMPLE ».", r["message"]
    assert_not Contact.exists?(b.id)
  end

  test "la comparaison : la fiche absorbée, son groupe d'abord, puis le même type seulement" do
    a = personne!("Alice", "Exemple", email: "alice@exemple.org")
    b = personne!("Alice", "Exemple")
    c = personne!("Chloé", "Autre")
    o = @hub.contacts.create!(kind: "organisation", organisation_name: "Coopérative Exemple")
    Participant.create!(contact: b)

    get "/api/v1/my/contacts/fusion", params: { contact_id: b.id }
    assert_response :success
    d = JSON.parse(response.body).fetch("contacts_fusion")
    assert_equal b.id, d.dig("perdant", "id")
    assert_equal({ "inscriptions" => 1, "etiquettes" => 0, "liens" => 0 }, d.dig("perdant", "transfert"))
    assert_equal [ a.id ], d["suggestions"].map { |f| f["id"] }
    ids = d["candidats"].map { |f| f["id"] }
    assert_includes ids, c.id
    assert_not_includes ids, o.id, "une organisation ne se fusionne pas dans une personne"
    assert_not_includes ids, a.id
    assert_equal 1, d["groupes_doublons"]

    get "/api/v1/my/contacts/fusion", params: { contact_id: b.id, q: "Chloé" }
    assert_equal [ c.id ], JSON.parse(response.body).dig("contacts_fusion", "candidats").map { |f| f["id"] }

    get "/api/v1/my/contacts/fusion", params: { q: "Coopérative" }
    d = JSON.parse(response.body).fetch("contacts_fusion")
    assert_nil d["perdant"]
    assert_equal [ o.id ], d["candidats"].map { |f| f["id"] }
  end

  test "une fiche d'un autre hub : 404 en lecture et en écriture, rien ne bouge" do
    a = personne!("Alice", "Exemple")
    ailleurs = personne!("Alice", "Exemple", hub: hubs(:catalunya))

    get "/api/v1/my/contacts/fusion", params: { contact_id: ailleurs.id }
    assert_response :not_found
    fusionner(a.id, ailleurs.id)
    assert_response :not_found
    fusionner(ailleurs.id, a.id)
    assert_response :not_found
    assert Contact.exists?(a.id)
    assert Contact.exists?(ailleurs.id)
  end

  test "tout ou rien : une fiche d'un autre type annule le groupe entier" do
    a = personne!("Alice", "Exemple")
    b = personne!("Alice", "Exemple")
    o = @hub.contacts.create!(kind: "organisation", organisation_name: "Coopérative Exemple")
    r = fusionner(a.id, [ b.id, o.id ])
    assert_response :unprocessable_content
    assert_equal "merge_refused", r.dig("error", "code")
    assert Contact.exists?(b.id), "la première fusion du groupe est annulée avec le reste"
    assert Contact.exists?(o.id)
  end

  test "rien à fusionner : 422, la fiche gardée seule ne s'absorbe pas" do
    a = personne!("Alice", "Exemple")
    r = fusionner(a.id, [ a.id ])
    assert_response :unprocessable_content
    assert_equal "nothing_to_merge", r.dig("error", "code")
    assert_equal "Coche au moins une fiche à fusionner.", r.dig("error", "message")
  end

  test "une écriture d'une autre origine est refusée" do
    a = personne!("Alice", "Exemple")
    b = personne!("Alice", "Exemple")
    post "/api/v1/my/contacts/fusion", params: { garder_id: a.id, absorber_ids: [ b.id ] }, as: :json, headers: { "Origin" => "https://ailleurs.example" }
    assert_response :forbidden
    assert Contact.exists?(b.id)
  end

  # ── RIEN NE SE PERD ─────────────────────────────────────────────────────────
  test "un groupe de trois : tout ce que portaient les fiches absorbées passe sur la fiche gardée" do
    gardee = personne!("Alice", "Exemple", email: "alice@exemple.org")
    b = personne!("Alice", "Exemple", phone: "+32 470 00 00 01")
    c = personne!("Exemple", "Alice", email: "alice.autre@exemple.org", city: "Namur")

    # L'historique Academy.
    inscriptions = [ Participant.create!(contact: b), Participant.create!(contact: c) ]
    # Les étiquettes et les organisations.
    tag = @hub.tags.create!(name: "bénévole")
    c.tags << tag
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Coopérative Exemple")
    ContactLink.create!(person_contact_id: b.id, organisation_contact_id: org.id)
    # Le lien membre (porté par la fiche absorbée seulement).
    membre = Member.for_email!("alice.membre@exemple.org", name: "Alice Exemple")
    b.update!(member: membre)
    # Le fil de la fiche : un commentaire et ses abonnés.
    fil = b.recording_for_spine
    commentaire = fil.comment!(creator: @autre, body: "<p>Rencontrée au marché</p>", summon: false)

    r = fusionner(gardee.id, [ b.id, c.id ])
    assert_response :success
    assert_equal "2 fiches fusionnées dans « Alice EXEMPLE ».", r["message"]
    assert_equal gardee.id, r.dig("gardee", "id")

    assert_not Contact.exists?(b.id)
    assert_not Contact.exists?(c.id)
    gardee.reload
    assert_equal [ gardee.id ] * 2, inscriptions.map { |p| p.reload.contact_id }, "l'historique Academy suit la personne"
    assert_includes gardee.tags, tag
    assert_includes gardee.linked_organisations, org
    assert_equal membre.id, gardee.member_id, "le lien membre est repris"
    assert_equal "+32 470 00 00 01", gardee.phone, "un champ vide est complété"
    assert_equal "Namur", gardee.city
    assert_equal "alice@exemple.org", gardee.email, "un champ rempli n'est jamais écrasé"
    assert_includes gardee.notes.to_plain_text, "alice.autre@exemple.org", "l'autre adresse passe aux notes"

    assert_equal gardee.recording.id, commentaire.reload.parent_id, "le commentaire passe sous la fiche gardée"
    assert gardee.recording.subscriptions.exists?(user_id: @autre.id), "son auteur reste abonné"
    assert_equal 2, Event.where(target: gardee.recording, action: "merged").count, "chaque fusion est tracée"
  end
end
