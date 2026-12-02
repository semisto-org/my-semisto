require "test_helper"

# A8 — Administratif › Fournisseurs en API, jumeau de l'écran v1
# (`Administratio::SuppliersController`) : le répertoire sans pagination
# (plafond, totaux sur tout le filtre), la fiche du panneau (un contact ou un
# nom tapé) et l'édition en ligne d'UN champ, avec la liste blanche de la
# cellule v1. Scope `administratio` croisé avec le grant, tout dans le hub.
class ApiAdministratioSuppliersTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    grant!(@user, :administratio, hub: @hub)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "admin", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @brico = @hub.contacts.create!(kind: "organisation", organisation_name: "Brico Exemple", email: "compta@brico.exemple.org")
  end

  def depense(supplier: "", contact: nil, euros: 100, status: "paid", date: Date.new(2026, 3, 10), structure: nil)
    @hub.expenses.create!(name: "Achat", supplier: supplier, supplier_contact: contact, amount_excl_vat_euros: euros.to_s,
                          vat_rate: "21", status: status, payment_type: "bank_transfer", invoice_date: date, structure: structure)
  end

  def lignes = response.parsed_body.dig("suppliers", "rows")

  test "sans jeton : 401 ; sans le scope administratio : 403" do
    get "/api/v1/administratio/suppliers"
    assert_response :unauthorized
    projecto = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    get "/api/v1/administratio/suppliers", headers: { "Authorization" => "Bearer #{projecto.raw_token}" }
    assert_response :forbidden
  end

  test "le répertoire : un contact et un nom tapé, totaux HTVA et « à payer » TTC sur tout le filtre" do
    depense(contact: @brico, euros: 100, status: "ready_for_payment")
    depense(supplier: "Papeterie Exemple", euros: 10)
    # Un nom tapé qui désigne un seul contact rejoint la ligne de ce contact.
    depense(supplier: " brico exemple ", euros: 5)

    get "/api/v1/administratio/suppliers", headers: @auth
    assert_response :success
    corps = response.parsed_body["suppliers"]
    assert_equal 2, corps["total_count"]
    assert_equal false, corps["capped"]
    assert_equal({ "expenses_excl_vat_cents" => 11_500, "revenues_excl_vat_cents" => 0, "to_pay_cents" => 12_100 }, corps["totals"])

    brico = lignes.find { |l| l["contact_id"] == @brico.id }
    assert_equal [ "Brico Exemple", "fournisseur", 2, 10_500, 12_705, 12_100, "compta@brico.exemple.org" ],
                 brico.values_at("name", "role", "expenses_count", "expenses_excl_vat_cents", "expenses_incl_vat_cents", "to_pay_cents", "email")
    papeterie = lignes.find { |l| l["name"] == "Papeterie Exemple" }
    assert_nil papeterie["contact_id"]
    assert_equal "2026-03-10", papeterie["last_piece_on"]
  end

  test "filtres : année, structure, recherche, rôle et tri" do
    depense(contact: @brico, euros: 100)
    depense(supplier: "Papeterie Exemple", euros: 10, date: Date.new(2025, 6, 1))

    get "/api/v1/administratio/suppliers", params: { year: 2025 }, headers: @auth
    assert_equal [ "Papeterie Exemple" ], lignes.map { _1["name"] }
    assert_equal 2025, response.parsed_body.dig("suppliers", "year")

    get "/api/v1/administratio/suppliers", params: { q: "papet" }, headers: @auth
    assert_equal [ "Papeterie Exemple" ], lignes.map { _1["name"] }

    get "/api/v1/administratio/suppliers", params: { roles: [ "client" ] }, headers: @auth
    assert_empty lignes

    get "/api/v1/administratio/suppliers", params: { sort: "depenses", direction: "asc" }, headers: @auth
    assert_equal [ "Papeterie Exemple", "Brico Exemple" ], lignes.map { _1["name"] }

    structure = @hub.structures.create!(name: "Autre structure")
    depense(supplier: "Atelier Exemple", euros: 1, structure: structure)
    get "/api/v1/administratio/suppliers", params: { structure_id: structure.id }, headers: @auth
    assert_equal [ "Atelier Exemple" ], lignes.map { _1["name"] }

    etrangere = @other_hub.structures.create!(name: "Structure d'ailleurs")
    get "/api/v1/administratio/suppliers", params: { structure_id: etrangere.id }, headers: @auth
    assert_response :not_found
  end

  test "sans pagination : au-delà du plafond, les lignes s'arrêtent, le pied compte tout et le dit" do
    3.times { |i| depense(supplier: "Fournisseur #{i}", euros: 1) }
    Api::V1::Administratio::SuppliersController.plafond = 2
    get "/api/v1/administratio/suppliers", headers: @auth
    corps = response.parsed_body["suppliers"]
    assert_equal [ 3, 2, true, 2 ], [ corps["total_count"], corps["cap"], corps["capped"], corps["rows"].size ]
    assert_equal 300, corps.dig("totals", "expenses_excl_vat_cents")
  ensure
    Api::V1::Administratio::SuppliersController.plafond = Api::V1::Administratio::SuppliersController::CAP
  end

  test "la fiche d'un contact : chiffres, fiche de facturation, dernières pièces ; jamais un contact d'un autre hub" do
    depense(contact: @brico, euros: 100, status: "ready_for_payment")
    @hub.revenues.create!(name: "Atelier", contact: @brico, amount_excl_vat_cents: 5_000, vat_rate: "0", date: Date.new(2026, 4, 1))

    get "/api/v1/administratio/suppliers/#{@brico.id}", headers: @auth
    assert_response :success
    f = response.parsed_body["supplier"]
    assert_equal [ @brico.id, "Brico Exemple", "les_deux", 12_100, 12_100, 1, 5_000, 1 ],
                 f.values_at("contact_id", "name", "role", "expenses_incl_vat_cents", "to_pay_cents", "expenses_count",
                             "revenues_incl_vat_cents", "revenues_count")
    assert_equal "compta@brico.exemple.org", f.dig("contact", "email")
    assert_equal [ "revenue", "expense" ], f["recent_pieces"].map { _1["type"] }
    assert_equal [ 2026 ], f["years"]

    autre = @other_hub.contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    get "/api/v1/administratio/suppliers/#{autre.id}", headers: @auth
    assert_response :not_found
  end

  test "la fiche d'un nom tapé ; un nom qui désigne un contact rend sa fiche ; un nom vide est refusé" do
    depense(supplier: "Papeterie Exemple", euros: 10)
    get "/api/v1/administratio/suppliers/by-name", params: { name: "  papeterie exemple " }, headers: @auth
    assert_response :success
    f = response.parsed_body["supplier"]
    assert_nil f["contact_id"]
    assert_nil f["contact"]
    assert_equal [ "papeterie exemple", 1 ], [ f["name"], f["expenses_count"] ]

    get "/api/v1/administratio/suppliers/by-name", params: { name: "BRICO EXEMPLE" }, headers: @auth
    assert_equal @brico.id, response.parsed_body.dig("supplier", "contact_id")

    get "/api/v1/administratio/suppliers/by-name", params: { name: " " }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "name_required", response.parsed_body.dig("error", "code")
  end

  test "édition en ligne : n° de TVA et e-mail seulement, mêmes validations que la cellule" do
    depense(contact: @brico, euros: 100)
    patch "/api/v1/administratio/suppliers/#{@brico.id}/field", params: { field: "email", value: " achats@brico.exemple.org " },
                                                                 headers: @auth, as: :json
    assert_response :success
    assert_equal "achats@brico.exemple.org", @brico.reload.email
    assert_equal "achats@brico.exemple.org", response.parsed_body.dig("row", "email")
    assert_equal 10_000, response.parsed_body.dig("row", "expenses_excl_vat_cents")

    patch "/api/v1/administratio/suppliers/#{@brico.id}/field", params: { field: "vat_number", value: "BE 0790.631.657" }, headers: @auth, as: :json
    assert_response :success
    assert_equal "BE0790631657", response.parsed_body.dig("contact", "vat_number")

    patch "/api/v1/administratio/suppliers/#{@brico.id}/field", params: { field: "vat_number", value: "BE123" }, headers: @auth, as: :json
    assert_response :unprocessable_content
    erreur = response.parsed_body["error"]
    assert_equal [ "invalid", "vat_number", "BE123" ], erreur.values_at("code", "field", "value")
    assert erreur["messages"].any?
    assert_equal "BE0790631657", @brico.reload.vat_number

    # Ce que la cellule n'édite pas, l'API ne l'édite pas.
    patch "/api/v1/administratio/suppliers/#{@brico.id}/field", params: { field: "organisation_name", value: "X" }, headers: @auth, as: :json
    assert_response :unprocessable_content
    assert_equal "field_not_editable", response.parsed_body.dig("error", "code")
    assert_equal "Brico Exemple", @brico.reload.organisation_name

    # Vider un champ le remet à nil, comme la cellule.
    patch "/api/v1/administratio/suppliers/#{@brico.id}/field", params: { field: "email", value: "" }, headers: @auth, as: :json
    assert_nil @brico.reload.email
  end

  test "édition en ligne : un exercice clôturé ne verrouille pas un contact (comme en v1)" do
    structure = Structure.default_for(@hub)
    depense(contact: @brico, euros: 100, structure: structure, date: Date.new(2025, 3, 10))
    @hub.fiscal_years.create!(structure: structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
        .update_column(:status, "closed")
    patch "/api/v1/administratio/suppliers/#{@brico.id}/field", params: { field: "email", value: "ok@brico.exemple.org", year: 2025 },
                                                                 headers: @auth, as: :json
    assert_response :success
    assert_equal "ok@brico.exemple.org", @brico.reload.email
  end

  test "édition en ligne : jamais un contact d'un autre hub, jamais sans le scope" do
    autre = @other_hub.contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    patch "/api/v1/administratio/suppliers/#{autre.id}/field", params: { field: "email", value: "x@exemple.org" }, headers: @auth, as: :json
    assert_response :not_found
    assert_nil autre.reload.email

    lecture = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    patch "/api/v1/administratio/suppliers/#{@brico.id}/field", params: { field: "email", value: "x@exemple.org" },
                                                                 headers: { "Authorization" => "Bearer #{lecture.raw_token}" }, as: :json
    assert_response :forbidden
  end

  test "le schéma OpenAPI publie les quatre chemins" do
    get "/api/v1/openapi.json", headers: @auth
    paths = response.parsed_body["paths"]
    assert paths.dig("/administratio/suppliers", "get")
    assert paths.dig("/administratio/suppliers/{id}", "get")
    assert paths.dig("/administratio/suppliers/by-name", "get")
    assert paths.dig("/administratio/suppliers/{id}/field", "patch")
  end
end
