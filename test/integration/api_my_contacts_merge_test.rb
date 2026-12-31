require "test_helper"

# v2 (C3) : les doublons et la fusion de contacts, pour les écrans React
# `/app/contacts/duplicates` et `/app/contacts/merge`.
#
#   GET  /api/v1/my/contacts/duplicates   les groupes (`ContactDuplicates`)
#   GET  /api/v1/my/contacts/merge     le choix, puis la comparaison
#   POST /api/v1/my/contacts/merge     une fiche gardée absorbe les autres
#
# La garde est celle de la v1 (la lentille Contacto du hub), une fiche d'un
# autre hub est introuvable (404), et la fusion ne perd rien : ce que portait
# la fiche absorbée se retrouve sur la fiche gardée.
class ApiMyContactsMergeTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)    # admin du hub
    @other_one = users(:two)  # membre du hub, avec la lentille
    [ @me, @other_one ].each { |u| InterfaceGrant.find_or_create_by!(user: u, hub: @hub, interface: "contacto") { |g| g.granted_by = @me } }
    sign_in(@me)
  end

  def sign_in(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def person!(first_name, name, hub: @hub, **attrs)
    hub.contacts.create!(kind: "person", first_name: first_name, last_name: name, **attrs)
  end

  def merge_records(keep, absorb)
    post "/api/v1/my/contacts/merge", params: { keep_id: keep, absorbed_ids: Array(absorb) }, as: :json, headers: ORIGIN
    JSON.parse(response.body) if response.body.present?
  end

  test "sans la lentille contacto : 403 en lecture comme en écriture, rien n'est fusionné" do
    a = person!("Alice", "Exemple", email: "alice@exemple.org")
    b = person!("Alice", "Exemple")
    InterfaceGrant.where(user: @me, hub: @hub, interface: "contacto").destroy_all
    get "/api/v1/my/contacts/duplicates"
    assert_response :forbidden
    get "/api/v1/my/contacts/merge"
    assert_response :forbidden
    merge_records(a.id, b.id)
    assert_response :forbidden
    assert Contact.exists?(b.id)
  end

  test "un jeton sans la portée contacto est refusé" do
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[academio])
    get "/api/v1/my/contacts/duplicates", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
  end

  test "les groupes sont ceux de la v1 : raisons, fiche proposée, ce que chaque fiche porte, rien d'un autre hub" do
    a = person!("Alice", "Exemple", email: "alice@exemple.org")
    b = person!("Exemple", "Alice", phone: "+32 470 12 34 56")
    Participant.create!(contact: b)
    person!("Alice", "Exemple", hub: hubs(:catalunya))
    person!("Bruno", "Seul")

    get "/api/v1/my/contacts/duplicates"
    assert_response :success
    d = JSON.parse(response.body).fetch("contacts_duplicates")
    assert_equal 1, d["total"]
    g = d["groups"].first
    assert_equal "person", g["type"]
    assert_equal [ { "key" => "nom", "label" => "même nom" } ], g["reasons"]
    assert_equal [ a.id, b.id ], g["records"].map { |f| f["id"] }
    assert_equal b.id, g["proposed_id"], "la fiche qui porte le plus est proposée, comme en v1"
    fb = g["records"].find { |f| f["id"] == b.id }
    assert_equal [ "1 inscription" ], fb["gate"]
    assert_equal "/contacto/contacts/#{b.id}", fb["url"]
    assert_equal "+32 470 12 34 56", fb["phone"]
  end

  test "un membre du hub avec la lentille voit et fusionne, comme en v1" do
    a = person!("Alice", "Exemple", email: "alice@exemple.org")
    b = person!("Alice", "Exemple")
    sign_in(@other_one)
    r = merge_records(a.id, b.id)
    assert_response :success
    assert_equal "1 fiche fusionnée dans « Alice EXEMPLE ».", r["message"]
    assert_not Contact.exists?(b.id)
  end

  test "la comparaison : la fiche absorbée, son groupe d'abord, puis le même type seulement" do
    a = person!("Alice", "Exemple", email: "alice@exemple.org")
    b = person!("Alice", "Exemple")
    c = person!("Chloé", "Autre")
    o = @hub.contacts.create!(kind: "organisation", organisation_name: "Coopérative Exemple")
    Participant.create!(contact: b)

    get "/api/v1/my/contacts/merge", params: { contact_id: b.id }
    assert_response :success
    d = JSON.parse(response.body).fetch("contacts_merge")
    assert_equal b.id, d.dig("losing", "id")
    assert_equal({ "registrations" => 1, "labels" => 0, "links" => 0 }, d.dig("losing", "transfer"))
    assert_equal [ a.id ], d["suggestions"].map { |f| f["id"] }
    ids = d["candidates"].map { |f| f["id"] }
    assert_includes ids, c.id
    assert_not_includes ids, o.id, "une organisation ne se fusionne pas dans une personne"
    assert_not_includes ids, a.id
    assert_equal 1, d["duplicate_groups"]

    get "/api/v1/my/contacts/merge", params: { contact_id: b.id, q: "Chloé" }
    assert_equal [ c.id ], JSON.parse(response.body).dig("contacts_merge", "candidates").map { |f| f["id"] }

    get "/api/v1/my/contacts/merge", params: { q: "Coopérative" }
    d = JSON.parse(response.body).fetch("contacts_merge")
    assert_nil d["losing"]
    assert_equal [ o.id ], d["candidates"].map { |f| f["id"] }
  end

  test "une fiche d'un autre hub : 404 en lecture et en écriture, rien ne bouge" do
    a = person!("Alice", "Exemple")
    elsewhere = person!("Alice", "Exemple", hub: hubs(:catalunya))

    get "/api/v1/my/contacts/merge", params: { contact_id: elsewhere.id }
    assert_response :not_found
    merge_records(a.id, elsewhere.id)
    assert_response :not_found
    merge_records(elsewhere.id, a.id)
    assert_response :not_found
    assert Contact.exists?(a.id)
    assert Contact.exists?(elsewhere.id)
  end

  test "tout ou rien : une fiche d'un autre type annule le groupe entier" do
    a = person!("Alice", "Exemple")
    b = person!("Alice", "Exemple")
    o = @hub.contacts.create!(kind: "organisation", organisation_name: "Coopérative Exemple")
    r = merge_records(a.id, [ b.id, o.id ])
    assert_response :unprocessable_content
    assert_equal "merge_refused", r.dig("error", "code")
    assert Contact.exists?(b.id), "la première fusion du groupe est annulée avec le reste"
    assert Contact.exists?(o.id)
  end

  test "rien à fusionner : 422, la fiche gardée seule ne s'absorbe pas" do
    a = person!("Alice", "Exemple")
    r = merge_records(a.id, [ a.id ])
    assert_response :unprocessable_content
    assert_equal "nothing_to_merge", r.dig("error", "code")
    assert_equal "Coche au moins une fiche à fusionner.", r.dig("error", "message")
  end

  test "une écriture d'une autre origine est refusée" do
    a = person!("Alice", "Exemple")
    b = person!("Alice", "Exemple")
    post "/api/v1/my/contacts/merge", params: { keep_id: a.id, absorbed_ids: [ b.id ] }, as: :json, headers: { "Origin" => "https://ailleurs.example" }
    assert_response :forbidden
    assert Contact.exists?(b.id)
  end

  # ── RIEN NE SE PERD ─────────────────────────────────────────────────────────
  test "un groupe de trois : tout ce que portaient les fiches absorbées passe sur la fiche gardée" do
    kept = person!("Alice", "Exemple", email: "alice@exemple.org")
    b = person!("Alice", "Exemple", phone: "+32 470 00 00 01")
    c = person!("Exemple", "Alice", email: "alice.autre@exemple.org", city: "Namur")

    # L'historique Academy.
    registrations = [ Participant.create!(contact: b), Participant.create!(contact: c) ]
    # Les étiquettes et les organisations.
    tag = @hub.tags.create!(name: "bénévole")
    c.tags << tag
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Coopérative Exemple")
    ContactLink.create!(person_contact_id: b.id, organisation_contact_id: org.id)
    # Le lien membre (porté par la fiche absorbée seulement).
    member = Member.for_email!("alice.membre@exemple.org", name: "Alice Exemple")
    b.update!(member: member)
    # Le fil de la fiche : un commentaire et ses abonnés.
    thread = b.recording_for_spine
    comment = thread.comment!(creator: @other_one, body: "<p>Rencontrée au marché</p>", summon: false)

    r = merge_records(kept.id, [ b.id, c.id ])
    assert_response :success
    assert_equal "2 fiches fusionnées dans « Alice EXEMPLE ».", r["message"]
    assert_equal kept.id, r.dig("kept", "id")

    assert_not Contact.exists?(b.id)
    assert_not Contact.exists?(c.id)
    kept.reload
    assert_equal [ kept.id ] * 2, registrations.map { |p| p.reload.contact_id }, "l'historique Academy suit la personne"
    assert_includes kept.tags, tag
    assert_includes kept.linked_organisations, org
    assert_equal member.id, kept.member_id, "le lien membre est repris"
    assert_equal "+32 470 00 00 01", kept.phone, "un champ vide est complété"
    assert_equal "Namur", kept.city
    assert_equal "alice@exemple.org", kept.email, "un champ rempli n'est jamais écrasé"
    assert_includes kept.notes.to_plain_text, "alice.autre@exemple.org", "l'autre adresse passe aux notes"

    assert_equal kept.recording.id, comment.reload.parent_id, "le commentaire passe sous la fiche gardée"
    assert kept.recording.subscriptions.exists?(user_id: @other_one.id), "son auteur reste abonné"
    assert_equal 2, Event.where(target: kept.recording, action: "merged").count, "chaque fusion est tracée"
  end
end
