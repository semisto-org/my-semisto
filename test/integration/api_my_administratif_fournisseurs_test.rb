require "test_helper"

# v2 : le répertoire des Fournisseurs d'Administratif
# (`GET /api/v1/my/administratif/fournisseurs`) et la fiche du tiroir
# (`/fournisseurs/:id`, `/fournisseurs/par-nom`). Le calcul de l'écran v1
# `/administratio/fournisseurs`, l'exercice choisi par l'écran, la même garde
# (grant `administratio` du hub courant), rien d'un autre hub.
class ApiMyAdministratifFournisseursTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administratif/fournisseurs".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @asbl = structures(:semisto_asbl)
    @brico = @hub.contacts.create!(kind: "organisation", organisation_name: "Brico Exemple", email: "compta@brico.exemple.org",
                                   vat_number: "BE0123456749", street: "Rue des Saules 4", postal_code: "4000", city: "Liège", country: "BE")
  end

  teardown { Administratio::FournisseursVue.plafond = Administratio::FournisseursVue::PLAFOND }

  def depense(supplier: "", contact: nil, euros: 100, status: "paid", date: Date.current, structure: @asbl)
    @hub.expenses.create!(name: "Achat", supplier: supplier, supplier_contact: contact, amount_excl_vat_euros: euros.to_s,
                          vat_rate: "21", status: status, payment_type: "bank_transfer", invoice_date: date, structure: structure)
  end

  def lire(params = {})
    get URL, params: params
    assert_response :success
    JSON.parse(response.body)["administratif_fournisseurs"]
  end

  test "sans le grant administratio : 403 sur la liste et la fiche" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
    get "#{URL}/#{@brico.id}"
    assert_response :forbidden
    get "#{URL}/par-nom", params: { nom: "Papeterie" }
    assert_response :forbidden
  end

  test "le répertoire : une ligne par contrepartie, totaux du pied, colonnes, coquille" do
    depense(contact: @brico, euros: 100, status: "ready_for_payment")
    depense(supplier: "Papeterie Exemple", euros: 10)
    # Un nom tapé qui désigne un seul contact rejoint sa ligne.
    depense(supplier: " brico exemple ", euros: 5)

    l = lire
    assert_equal 2, l["total"]
    assert_not l["tronque"]
    assert_equal({ "depenses" => 11_500, "recettes" => 0, "a_payer" => 12_100 }, l["totaux"])
    brico = l["lignes"].find { _1["contact_id"] == @brico.id }
    assert_equal [ "c#{@brico.id}", "Brico Exemple", "fournisseur", 2, 10_500, 12_100, "BE0123456749", "compta@brico.exemple.org", "Liège" ],
                 [ brico["cle"], brico["name"], brico.dig("role", "cle"), brico["pieces"], brico["depenses"], brico["a_payer"],
                   brico["vat_number"], brico["email"], brico["city"] ]
    papeterie = l["lignes"].find { _1["name"] == "Papeterie Exemple" }
    assert_equal [ "n:Papeterie Exemple", nil ], papeterie.values_at("cle", "contact_id")
    assert_equal "suppliers", l.dig("colonnes", "table")
    assert_includes l.dig("colonnes", "ordre"), "vat_number"
    assert_equal "N° de TVA", l.dig("colonnes", "libelles", "vat_number")
    # La coquille : l'entrée Fournisseurs mène à l'écran v2.
    entree = l.dig("barre", "groupes").flat_map { _1["entrees"] }.find { _1["cle"] == "suppliers" }
    assert_match %r{\A/app/administratif/fournisseurs\?}, entree["url"]
  end

  test "les filtres de la v1 : recherche, rôles, tri ; l'exercice choisi ; une structure d'un autre hub ne filtre rien" do
    depense(contact: @brico, euros: 100)
    depense(supplier: "Papeterie Exemple", euros: 10, date: Date.new(2025, 6, 1))
    @hub.revenues.create!(name: "Atelier", contact: @brico, amount_excl_vat_cents: 5_000, vat_rate: "0", date: Date.current, structure: @asbl)

    assert_equal [ "Brico Exemple" ], lire(exercice: Date.current.year)["lignes"].map { _1["name"] }
    assert_equal [ "Papeterie Exemple" ], lire(exercice: 2025)["lignes"].map { _1["name"] }
    assert_equal 2, lire(exercice: "tous")["total"]
    assert_equal [ "Papeterie Exemple" ], lire(exercice: "tous", q: "papet")["lignes"].map { _1["name"] }
    assert_equal [ "Brico Exemple" ], lire(exercice: "tous", roles: [ "les_deux" ])["lignes"].map { _1["name"] }
    assert_equal [ "Papeterie Exemple", "Brico Exemple" ], lire(exercice: "tous", tri: "depenses", sens: "asc")["lignes"].map { _1["name"] }
    filtres = lire(exercice: "tous", q: "papet", roles: %w[client inconnu])["filtres"]
    assert_equal [ "papet", [ "client" ], true ], filtres.values_at("q", "roles", "actifs")

    etrangere = @other_hub.structures.create!(name: "Structure d'ailleurs")
    assert_equal 2, lire(exercice: "tous", structure_id: etrangere.id)["total"]
  end

  test "l'exercice propre d'une structure (non civil) borne le répertoire et la fiche" do
    @hub.fiscal_years.create!(structure: @asbl, starts_on: Date.new(2025, 7, 1), ends_on: Date.new(2026, 6, 30))
    depense(contact: @brico, euros: 100, date: Date.new(2026, 3, 1))
    depense(contact: @brico, euros: 50, date: Date.new(2025, 3, 1))

    l = lire(exercice: 2025, structure_id: @asbl.id)
    assert_equal 10_000, l["lignes"].sole["depenses"], "mars 2026 est dans l'exercice 2025-2026, mars 2025 n'y est pas"

    get "#{URL}/#{@brico.id}", params: { exercice: 2025, structure_id: @asbl.id }
    assert_equal [ 12_100, 1 ], JSON.parse(response.body)["fournisseur"]["chiffres"].values_at("depenses_ttc", "depenses_nb")
  end

  test "au-delà du plafond, la liste s'arrête et le dit ; les totaux portent sur tout le filtre" do
    3.times { |i| depense(supplier: "Fournisseur #{i}", euros: 1) }
    Administratio::FournisseursVue.plafond = 2
    l = lire
    assert_equal [ 3, 2, true, 2 ], [ l["total"], l["plafond"], l["tronque"], l["lignes"].size ]
    assert_equal 300, l.dig("totaux", "depenses")
  end

  test "aucune requête par rangée : le nombre de requêtes ne grandit pas avec la liste" do
    compter = lambda do
      n = 0
      abonne = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, p|
        n += 1 unless p[:name] == "SCHEMA" || p[:cached]
      end
      lire(exercice: "tous")
      ActiveSupport::Notifications.unsubscribe(abonne)
      n
    end
    2.times { |i| c = @hub.contacts.create!(kind: "organisation", organisation_name: "Société #{i}"); depense(contact: c) }
    depense(supplier: "Nom tapé initial")
    peu = compter.call
    10.times { |i| c = @hub.contacts.create!(kind: "organisation", organisation_name: "Entreprise #{i}"); depense(contact: c) }
    5.times { |i| depense(supplier: "Nom tapé #{i}") }
    assert_equal peu, compter.call
  end

  test "la fiche d'un contact : chiffres, facturation, dernières pièces ; jamais un contact d'un autre hub" do
    depense(contact: @brico, euros: 100, status: "ready_for_payment", date: Date.current - 1)
    @hub.revenues.create!(name: "Atelier", contact: @brico, amount_excl_vat_cents: 5_000, vat_rate: "0", date: Date.current, structure: @asbl)

    get "#{URL}/#{@brico.id}"
    assert_response :success
    f = JSON.parse(response.body)["fournisseur"]
    assert_equal [ @brico.id, "Brico Exemple", "les_deux" ], [ f["contact_id"], f["nom"], f.dig("role", "cle") ]
    assert_equal [ 12_100, 1, 5_000, 1, 12_100 ], f["chiffres"].values_at("depenses_ttc", "depenses_nb", "recettes_ttc", "recettes_nb", "a_payer")
    assert_equal({ "vat_number" => "BE0123456749", "email" => "compta@brico.exemple.org", "adresse" => "Rue des Saules 4, 4000 Liège, BE" }, f["facturation"])
    assert_equal %w[recette depense], f["pieces"].map { _1["type"] }
    assert_match %r{\A/app/administratif/depenses\?piece=\d+\z}, f["pieces"].last["url"]
    assert_match %r{\A/app/administratif/recettes\?piece=\d+\z}, f["pieces"].first["url"], "une recette s'ouvre dans le tiroir des Recettes v2"

    autre = @other_hub.contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    get "#{URL}/#{autre.id}"
    assert_response :not_found
  end

  test "la fiche d'un nom tapé ; un nom qui désigne un contact rend sa fiche ; un nom vide est refusé" do
    depense(supplier: "Papeterie Exemple", euros: 10)
    get "#{URL}/par-nom", params: { nom: "  Papeterie Exemple " }
    f = JSON.parse(response.body)["fournisseur"]
    assert_equal [ nil, "Papeterie Exemple", nil, 1 ], [ f["contact_id"], f["nom"], f["facturation"], f.dig("chiffres", "depenses_nb") ]

    get "#{URL}/par-nom", params: { nom: "brico exemple" }
    assert_equal @brico.id, JSON.parse(response.body).dig("fournisseur", "contact_id")

    get "#{URL}/par-nom", params: { nom: " " }
    assert_response :unprocessable_content
  end

  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  test "modifier la fiche de facturation : les champs de la v1, un autre ignoré, jamais un contact d'un autre hub" do
    patch "#{URL}/#{@brico.id}", params: { contact: { vat_number: " BE 0123.456.749 ", email: "factures@brico.exemple.org", city: "Namur",
                                                      street: " ", hub_id: @other_hub.id, kind: "person" } },
                                 as: :json, headers: MEME_ORIGINE
    assert_response :success
    @brico.reload
    assert_equal [ "factures@brico.exemple.org", "Namur", "", @hub.id, "organisation" ], [ @brico.email, @brico.city, @brico.street.to_s, @brico.hub_id, @brico.kind ]
    f = response.parsed_body["fournisseur"]
    assert_equal "factures@brico.exemple.org", f.dig("contact", "email")
    assert_equal @brico.vat_number, f.dig("facturation", "vat_number")

    # Un n° de TVA invalide est refusé comme en v1, avec le message du champ.
    tva = @brico.reload.vat_number
    patch "#{URL}/#{@brico.id}", params: { contact: { vat_number: "BE0123456700" } }, as: :json, headers: MEME_ORIGINE
    assert_response :unprocessable_content
    assert_equal "invalid", response.parsed_body.dig("error", "code")
    assert response.parsed_body.dig("error", "champs", "vat_number").present?
    assert_equal tva, @brico.reload.vat_number

    autre = @other_hub.contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    patch "#{URL}/#{autre.id}", params: { contact: { email: "x@exemple.org" } }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
    assert_nil autre.reload.email

    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    patch "#{URL}/#{@brico.id}", params: { contact: { city: "Liège" } }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
  end

  test "modifier la fiche de facturation ne passe que par l'écran : un jeton, même administratio, est refusé (403 screen_only)" do
    token = ApiToken.create!(user: @user, hub: @hub, name: "admin", scopes: %w[administratio])
    bearer = { "Authorization" => "Bearer #{token.raw_token}" }
    patch "#{URL}/#{@brico.id}", params: { contact: { city: "Namur" } }, as: :json, headers: bearer
    assert_response :forbidden
    assert_equal "screen_only", response.parsed_body.dig("error", "code")
    assert_equal "Liège", @brico.reload.city
  end

  test "modifier la fiche de facturation est refusé pendant une prise d'identité (403 impersonation_refused), la lecture reste" do
    superadmin = users(:two)
    superadmin.update!(superadmin: true)
    @hub.memberships.find_or_create_by!(user: superadmin) { |m| m.role = "admin" }
    sign_in_as superadmin
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: @user.id, hub_id: @hub.id }
    assert ImpersonationSession.order(:id).last

    get "#{URL}/#{@brico.id}"
    assert_response :success
    patch "#{URL}/#{@brico.id}", params: { contact: { city: "Namur" } }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
    assert_equal "impersonation_refused", response.parsed_body.dig("error", "code")
    assert_equal "Liège", @brico.reload.city
  end

  test "l'OpenAPI décrit le répertoire et la fiche" do
    get "/api/v1/openapi.json"
    paths = JSON.parse(response.body)["paths"]
    assert_match(/no(ne)? per row/, paths.dig("/my/administratif/fournisseurs", "get", "summary"))
    assert paths.dig("/my/administratif/fournisseurs/{id}", "get")
    assert paths.dig("/my/administratif/fournisseurs/{id}", "patch")
    assert paths.dig("/my/administratif/fournisseurs/par-nom", "get")
  end
end
