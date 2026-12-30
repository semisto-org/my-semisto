require "test_helper"

# v2 (C1) : la liste de la lentille Contacts (`GET /api/v1/my/contacts`) et son
# export CSV (`GET /api/v1/my/contacts/export`), pour l'écran React
# `/app/contacts`. Les règles de l'écran v1 `/contacto/contacts`, la même garde
# (le grant `contacto` dans le hub courant), et rien d'un autre hub.
class ApiMyContactsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)    # admin du hub
    @autre = users(:two)  # membre du hub
    [ @moi, @autre ].each { |u| InterfaceGrant.find_or_create_by!(user: u, hub: @hub, interface: "contacto") { |g| g.granted_by = @moi } }
    sign_in_as @moi
    post switch_hub_path(@hub)
  end

  def personne!(prenom, nom, hub: @hub, **attrs)
    hub.contacts.create!(kind: "person", first_name: prenom, last_name: nom, **attrs)
  end

  def organisation!(nom, hub: @hub, **attrs)
    hub.contacts.create!(kind: "organisation", organisation_name: nom, **attrs)
  end

  def lire(params = {})
    get "/api/v1/my/contacts", params: params
    assert_response :success
    JSON.parse(response.body).fetch("contacts_liste")
  end

  def noms(liste) = liste["lignes"].map { |l| l["nom"] }

  def auth_for(user, scopes)
    token = ApiToken.create!(user: user, hub: @hub, name: "test", scopes: scopes)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  test "sans le grant contacto : 403, liste et export" do
    InterfaceGrant.where(user: @moi, hub: @hub, interface: "contacto").destroy_all
    get "/api/v1/my/contacts"
    assert_response :forbidden
    get "/api/v1/my/contacts/export"
    assert_response :forbidden
  end

  test "un jeton sans la portée contacto est refusé" do
    get "/api/v1/my/contacts", headers: auth_for(@moi, %w[academio])
    assert_response :forbidden
    get "/api/v1/my/contacts", headers: auth_for(@moi, %w[contacto])
    assert_response :success
  end

  test "les personnes par défaut, les organisations sur demande, rien d'un autre hub" do
    personne!("Alice", "Exemple", email: "alice@exemple.org")
    organisation!("Pépinière Exemple")
    personne!("Bruno", "Ailleurs", hub: hubs(:catalunya))

    liste = lire
    assert_equal "person", liste["type"]
    assert_includes noms(liste), "Alice EXEMPLE"
    assert_not_includes noms(liste), "Pépinière Exemple"
    assert_not_includes noms(liste), "Bruno AILLEURS"

    orgs = lire(type: "organisation")
    assert_equal "organisation", orgs["type"]
    assert_includes noms(orgs), "Pépinière Exemple"
    assert_not_includes noms(orgs), "Alice EXEMPLE"
    assert_equal "/app/contacts/new?kind=organisation", orgs["liens"]["nouveau"]
  end

  test "la recherche compte aussi ce qu'elle trouve dans l'autre famille" do
    personne!("Alice", "Verger", email: "alice@exemple.org")
    organisation!("Verger Exemple")
    liste = lire(q: "verger")
    assert_equal [ "Alice VERGER" ], noms(liste)
    assert_equal 1, liste["autre_famille"]
    assert_nil lire["autre_famille"]
  end

  test "le filtre par étiquette, limité aux étiquettes du hub" do
    alice = personne!("Alice", "Exemple")
    personne!("Bruno", "Exemple")
    tag = @hub.tags.create!(name: "Bénévole")
    ContactTag.create!(contact: alice, tag: tag)

    liste = lire(tag_id: tag.id)
    assert_equal [ "Alice EXEMPLE" ], noms(liste)
    assert_equal [ "Bénévole" ], liste["lignes"].first["etiquettes"]
    assert_includes liste["etiquettes"], { "id" => tag.id, "nom" => "Bénévole" }
    assert_equal tag.id, liste["filtres"]["tag_id"]
  end

  test "le filtre Accès My Semisto : on = membre ASBL, off = le reste ; personnes seulement" do
    membre = Member.create!(email: "membre@exemple.org", name: "Mia Membre", locale: "fr")
    MemberEnrollment.create!(member: membre, hub: @hub, status: "active", joined_on: Date.current)
    personne!("Mia", "Membre", email: "Membre@exemple.org")
    personne!("Noé", "Externe", email: "noe@exemple.org")

    assert_equal [ "Mia MEMBRE" ], noms(lire(acces: "on"))
    assert_equal [ "Noé EXTERNE" ], noms(lire(acces: "off"))
    assert_nil lire(type: "organisation", acces: "on")["filtres"]["acces"]
  end

  test "deux tris : Nom et Mise à jour (par défaut, décroissante)" do
    a = personne!("Zoé", "Abeille")
    b = personne!("Yves", "Bourdon")
    a.update_columns(updated_at: 2.days.ago)
    b.update_columns(updated_at: 1.day.ago)

    assert_equal [ "Yves BOURDON", "Zoé ABEILLE" ], noms(lire)
    assert_equal "updated", lire["filtres"]["tri"]
    assert_equal [ "Zoé ABEILLE", "Yves BOURDON" ], noms(lire(tri: "nom", sens: "asc"))
    assert_equal [ "Yves BOURDON", "Zoé ABEILLE" ], noms(lire(tri: "nom", sens: "desc"))
    assert_equal "updated", lire(tri: "n'importe quoi")["filtres"]["tri"]
  end

  test "60 par page, la page demandée bornée" do
    61.times { |i| personne!("P#{i}", "Exemple") }
    premiere = lire
    assert_equal 60, premiere["lignes"].size
    assert_equal 2, premiere["pages"]
    assert_equal 61, premiere["total"]
    assert_equal 1, lire(page: 2)["lignes"].size
    assert_equal 2, lire(page: 99)["page"]
  end

  test "la cellule Accès n'est donnée qu'aux admins du hub, comme le partiel v1" do
    membre = Member.create!(email: "membre@exemple.org", name: "Mia Membre", locale: "fr")
    MemberEnrollment.create!(member: membre, hub: @hub, status: "active", joined_on: Date.current)
    personne!("Mia", "Membre", email: "membre@exemple.org")
    personne!("Noé", "Externe", email: "noe@exemple.org")
    personne!("Sam", "Sansmail")

    liste = lire(tri: "nom")
    assert liste["admin"]
    assert_equal({ "Mia MEMBRE" => "membre", "Noé EXTERNE" => "promouvoir", "Sam SANSMAIL" => "sans_email" },
                 liste["lignes"].to_h { |l| [ l["nom"], l["acces"] ] })

    sign_in_as @autre
    post switch_hub_path(@hub)
    liste = lire
    assert_not liste["admin"]
    assert(liste["lignes"].all? { |l| l["acces"].nil? })
  end

  test "l'export CSV reprend le même filtre, sans pagination, et les mêmes colonnes" do
    61.times { |i| personne!("P#{i}", "Exemple") }
    alice = personne!("Alice", "Verger", email: "alice@exemple.org", phone: "+32 470 00 00 00")
    organisation!("Verger Exemple")
    org = organisation!("Coopérative Exemple")
    ContactLink.create!(person: alice, organisation: org)

    get "/api/v1/my/contacts/export"
    assert_response :success
    assert_match %r{text/csv}, response.media_type
    assert_match(/attachment; filename="contacts-personnes-\d{4}-\d{2}-\d{2}\.csv"/, response.headers["Content-Disposition"])
    corps = response.body.force_encoding("UTF-8")
    assert corps.start_with?("\uFEFF")
    rangees = CSV.parse(corps.delete_prefix("\uFEFF"), col_sep: ";")
    assert_equal [ "Nom", "E-mail", "Téléphone", "Organisations", "Étiquettes", "Accès My Semisto", "Dernière connexion", "Mise à jour" ], rangees.first
    assert_equal 62, rangees.size - 1

    get "/api/v1/my/contacts/export", params: { q: "verger" }
    rangees = CSV.parse(response.body.force_encoding("UTF-8").delete_prefix("\uFEFF"), col_sep: ";")
    assert_equal [ "Alice VERGER" ], rangees.drop(1).map(&:first)
    assert_equal [ "alice@exemple.org", "+32 470 00 00 00" ], rangees[1][1, 2]
    assert_equal "Coopérative Exemple", rangees[1][3]

    get "/api/v1/my/contacts/export", params: { type: "organisation" }
    rangees = CSV.parse(response.body.force_encoding("UTF-8").delete_prefix("\uFEFF"), col_sep: ";")
    assert_equal [ "Nom", "E-mail", "Téléphone", "Site web", "Étiquettes", "Mise à jour" ], rangees.first
    assert_not(rangees.drop(1).any? { |r| r.first == "Alice VERGER" })
  end

  test "l'export : rien d'un autre hub, et la cellule Accès vide pour un non-admin" do
    personne!("Noé", "Externe", email: "noe@exemple.org")
    personne!("Bruno", "Ailleurs", hub: hubs(:catalunya))

    get "/api/v1/my/contacts/export"
    rangees = CSV.parse(response.body.force_encoding("UTF-8").delete_prefix("\uFEFF"), col_sep: ";")
    assert_equal [ "Noé EXTERNE" ], rangees.drop(1).map(&:first)
    assert_equal "Non membre", rangees[1][5]

    sign_in_as @autre
    post switch_hub_path(@hub)
    get "/api/v1/my/contacts/export"
    rangees = CSV.parse(response.body.force_encoding("UTF-8").delete_prefix("\uFEFF"), col_sep: ";")
    assert_equal "", rangees[1][5].to_s
  end

  test "l'export neutralise une cellule qui commencerait une formule" do
    personne!("=HYPERLINK(\"x\")", "Exemple")
    personne!("Pia", "Exemple", phone: "+SUM(1)")
    get "/api/v1/my/contacts/export"
    rangees = CSV.parse(response.body.force_encoding("UTF-8").delete_prefix("\uFEFF"), col_sep: ";")
    assert(rangees.drop(1).any? { |r| r.first.start_with?("'=HYPERLINK") })
    assert_not(rangees.drop(1).any? { |r| r.first.start_with?("=") })
    assert(rangees.drop(1).any? { |r| r[2] == "'+SUM(1)" })
  end

  test "l'export est plafonné : au-delà, un refus nommé que l'écran annonce d'avance" do
    personne!("Léa", "Exemple")
    personne!("Zoé", "Exemple")
    assert_equal ContactsListe::EXPORT_MAX, lire["export_max"]
    ContactsListe.export_max = 1
    assert_equal 1, lire["export_max"]
    get "/api/v1/my/contacts/export"
    assert_response :unprocessable_content
    assert_equal "export_trop_grand", response.parsed_body.dig("error", "code")
    assert_match "limité à 1 contacts", response.parsed_body.dig("error", "messages").first
    get "/api/v1/my/contacts/export", params: { q: "Zoé" }
    assert_response :success
  ensure
    ContactsListe.export_max = nil
  end

  test "au-delà de 10 exports par minute : 429 nommé" do
    ContactsListe::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    10.times do
      get "/api/v1/my/contacts/export"
      assert_response :success
    end
    get "/api/v1/my/contacts/export"
    assert_response :too_many_requests
    assert_equal "rate_limited", response.parsed_body.dig("error", "code")
  ensure
    ContactsListe::Cadence.backend = nil
  end
  test "la dernière visite : le plus récent du portail et de l'app ; « jamais venu » pour un accès jamais utilisé ; « promouvoir » pour un non-membre" do
    membre = Member.create!(email: "visiteuse@exemple.org", name: "Visiteuse Portail")
    membre.update_column(:last_seen_at, 3.days.ago)
    visiteuse = personne!("Visiteuse", "Portail", email: "visiteuse@exemple.org", member: membre)
    users(:two).member.update_column(:last_seen_at, 20.days.ago)
    users(:two).update_column(:last_seen_at, 2.hours.ago)
    interne = personne!("Compte", "Interne", email: users(:two).member.email) # résolu par e-mail, sans lien
    sans = personne!("Sans", "Acces", email: "rien@exemple.org")
    jamais_membre = Member.create!(email: "jamais@exemple.org", name: "Jamais Venue")
    MemberEnrollment.create!(member: jamais_membre, hub: @hub, status: "active", joined_on: Date.current)
    jamais = personne!("Jamais", "Venue", email: "jamais@exemple.org", member: jamais_membre)

    lignes = lire["lignes"].index_by { |l| l["id"] }
    assert_in_delta 3.days.ago.to_i, Time.zone.parse(lignes[visiteuse.id]["derniere_visite"]).to_i, 60
    assert_in_delta 2.hours.ago.to_i, Time.zone.parse(lignes[interne.id]["derniere_visite"]).to_i, 60
    assert_nil lignes[sans.id]["derniere_visite"], "le contact sans accès n'affiche pas de date"
    assert_equal "promouvoir", lignes[sans.id]["acces"], "un non-membre avec e-mail : le bouton « Promouvoir en membre »"
    assert lignes[jamais.id]["jamais_venu"], "un membre avec accès qui n'est jamais venu : « Jamais »"
    assert_not lignes[visiteuse.id]["jamais_venu"]
  end
end
