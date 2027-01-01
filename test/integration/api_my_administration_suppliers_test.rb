require "test_helper"

# v2 : le répertoire des Fournisseurs d'Administratif
# (`GET /api/v1/my/administration/suppliers`) et la fiche du tiroir
# (`/fournisseurs/:id`, `/fournisseurs/par-nom`). Le calcul de l'écran v1
# `/administratio/fournisseurs`, l'exercice choisi par l'écran, la même garde
# (grant `administratio` du hub courant), rien d'un autre hub.
class ApiMyAdministrationSuppliersTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administration/suppliers".freeze

  setup do
    travel_to Time.zone.local(2026, 12, 10, 12) # les pièces du décor sont datées de 2026
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @asbl = structures(:semisto_asbl)
    @brico = @hub.contacts.create!(kind: "organisation", organisation_name: "Brico Exemple", email: "compta@brico.exemple.org",
                                   vat_number: "BE0123456749", phone: "+32 4 000 00 00", street: "Rue des Saules 4", postal_code: "4000", city: "Liège", country: "BE")
  end

  teardown { Administratio::SuppliersView.cap = Administratio::SuppliersView::CAP }

  def expense(supplier: "", contact: nil, euros: 100, status: "paid", date: Date.current, structure: @asbl)
    @hub.expenses.create!(name: "Achat", supplier: supplier, supplier_contact: contact, amount_excl_vat_euros: euros.to_s,
                          vat_rate: "21", status: status, payment_type: "bank_transfer", invoice_date: date, structure: structure)
  end

  def read(params = {})
    get URL, params: params
    assert_response :success
    JSON.parse(response.body)["administration_suppliers"]
  end

  test "sans le grant administratio : 403 sur la liste et la fiche" do
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
    get "#{URL}/#{@brico.id}"
    assert_response :forbidden
    get "#{URL}/by-name", params: { name: "Papeterie" }
    assert_response :forbidden
  end

  test "le répertoire : une ligne par contrepartie, totaux du pied, colonnes, coquille" do
    expense(contact: @brico, euros: 100, status: "ready_for_payment")
    expense(supplier: "Papeterie Exemple", euros: 10)
    # Un nom tapé qui désigne un seul contact rejoint sa ligne.
    expense(supplier: " brico exemple ", euros: 5)

    l = read
    assert_equal 2, l["total"]
    assert_not l["truncated"]
    assert_equal({ "expenses" => 11_500, "revenues" => 0, "to_pay" => 12_100 }, l["totals"])
    brico = l["rows"].find { _1["contact_id"] == @brico.id }
    assert_equal [ "c#{@brico.id}", "Brico Exemple", "supplier", 2, 10_500, 12_100, "BE0123456749", "compta@brico.exemple.org", "Liège" ],
                 [ brico["key"], brico["name"], brico.dig("role", "key"), brico["records"], brico["expenses"], brico["to_pay"],
                   brico["vat_number"], brico["email"], brico["city"] ]
    stationery = l["rows"].find { _1["name"] == "Papeterie Exemple" }
    assert_equal [ "n:Papeterie Exemple", nil ], stationery.values_at("key", "contact_id")
    assert_equal "suppliers", l.dig("columns", "table")
    assert_includes l.dig("columns", "order"), "vat_number"
    assert_equal "N° de TVA", l.dig("columns", "labels", "vat_number")
    # La coquille : l'entrée Fournisseurs mène à l'écran v2.
    entry = l.dig("bar", "groups").flat_map { _1["entries"] }.find { _1["key"] == "suppliers" }
    assert_match %r{\A/app/administration/suppliers\?}, entry["url"]
  end

  test "les filtres de la v1 : recherche, rôles, tri ; l'exercice choisi ; une structure d'un autre hub ne filtre rien" do
    expense(contact: @brico, euros: 100)
    expense(supplier: "Papeterie Exemple", euros: 10, date: Date.new(2025, 6, 1))
    @hub.revenues.create!(name: "Atelier", contact: @brico, amount_excl_vat_cents: 5_000, vat_rate: "0", date: Date.current, structure: @asbl)

    assert_equal [ "Brico Exemple" ], read(fiscal_year: Date.current.year)["rows"].map { _1["name"] }
    assert_equal [ "Papeterie Exemple" ], read(fiscal_year: 2025)["rows"].map { _1["name"] }
    assert_equal 2, read(fiscal_year: "all")["total"]
    assert_equal [ "Papeterie Exemple" ], read(fiscal_year: "all", q: "papet")["rows"].map { _1["name"] }
    assert_equal [ "Brico Exemple" ], read(fiscal_year: "all", roles: [ "les_deux" ])["rows"].map { _1["name"] }
    assert_equal [ "Papeterie Exemple", "Brico Exemple" ], read(fiscal_year: "all", sort: "depenses", direction: "asc")["rows"].map { _1["name"] }
    filters = read(fiscal_year: "all", q: "papet", roles: %w[client inconnu])["filters"]
    assert_equal [ "papet", [ "client" ], true ], filters.values_at("q", "roles", "active")

    foreign = @other_hub.structures.create!(name: "Structure d'ailleurs")
    assert_equal 2, read(fiscal_year: "all", structure_id: foreign.id)["total"]
  end

  test "l'exercice propre d'une structure (non civil) borne le répertoire et la fiche" do
    @hub.fiscal_years.create!(structure: @asbl, starts_on: Date.new(2025, 7, 1), ends_on: Date.new(2026, 6, 30))
    expense(contact: @brico, euros: 100, date: Date.new(2026, 3, 1))
    expense(contact: @brico, euros: 50, date: Date.new(2025, 3, 1))

    l = read(fiscal_year: 2025, structure_id: @asbl.id)
    assert_equal 10_000, l["rows"].sole["expenses"], "mars 2026 est dans l'exercice 2025-2026, mars 2025 n'y est pas"

    get "#{URL}/#{@brico.id}", params: { fiscal_year: 2025, structure_id: @asbl.id }
    assert_equal [ 12_100, 1 ], JSON.parse(response.body)["supplier"]["figures"].values_at("expenses_incl_vat", "expenses_count")
  end

  test "au-delà du plafond, la liste s'arrête et le dit ; les totaux portent sur tout le filtre" do
    3.times { |i| expense(supplier: "Fournisseur #{i}", euros: 1) }
    Administratio::SuppliersView.cap = 2
    l = read
    assert_equal [ 3, 2, true, 2 ], [ l["total"], l["cap"], l["truncated"], l["rows"].size ]
    assert_equal 300, l.dig("totals", "expenses")
  end

  test "aucune requête par rangée : le nombre de requêtes ne grandit pas avec la liste" do
    count = lambda do
      n = 0
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, p|
        n += 1 unless p[:name] == "SCHEMA" || p[:cached]
      end
      read(fiscal_year: "all")
      ActiveSupport::Notifications.unsubscribe(subscriber)
      n
    end
    2.times { |i| c = @hub.contacts.create!(kind: "organisation", organisation_name: "Société #{i}"); expense(contact: c) }
    expense(supplier: "Nom tapé initial")
    little = count.call
    10.times { |i| c = @hub.contacts.create!(kind: "organisation", organisation_name: "Entreprise #{i}"); expense(contact: c) }
    5.times { |i| expense(supplier: "Nom tapé #{i}") }
    assert_equal little, count.call
  end

  test "la fiche d'un contact : chiffres, facturation, dernières pièces ; jamais un contact d'un autre hub" do
    expense(contact: @brico, euros: 100, status: "ready_for_payment", date: Date.current - 1)
    @hub.revenues.create!(name: "Atelier", contact: @brico, amount_excl_vat_cents: 5_000, vat_rate: "0", date: Date.current, structure: @asbl)

    get "#{URL}/#{@brico.id}"
    assert_response :success
    f = JSON.parse(response.body)["supplier"]
    assert_equal [ @brico.id, "Brico Exemple", "both" ], [ f["contact_id"], f["name"], f.dig("role", "key") ]
    assert_equal [ 12_100, 1, 5_000, 1, 12_100 ], f["figures"].values_at("expenses_incl_vat", "expenses_count", "revenues_incl_vat", "revenues_count", "to_pay")
    assert_equal({ "vat_number" => "BE0123456749", "email" => "compta@brico.exemple.org", "phone" => "+32 4 000 00 00", "address" => "Rue des Saules 4, 4000 Liège, BE" }, f["billing"])
    assert_equal %w[recette depense], f["records"].map { _1["type"] }
    assert_match %r{\A/app/administration/expenses\?record=\d+\z}, f["records"].last["url"]
    assert_match %r{\A/app/administration/revenues\?record=\d+\z}, f["records"].first["url"], "une recette s'ouvre dans le tiroir des Recettes v2"

    other = @other_hub.contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    get "#{URL}/#{other.id}"
    assert_response :not_found
  end

  test "la fiche d'un nom tapé ; un nom qui désigne un contact rend sa fiche ; un nom vide est refusé" do
    expense(supplier: "Papeterie Exemple", euros: 10)
    get "#{URL}/by-name", params: { name: "  Papeterie Exemple " }
    f = JSON.parse(response.body)["supplier"]
    assert_equal [ nil, "Papeterie Exemple", nil, 1 ], [ f["contact_id"], f["name"], f["billing"], f.dig("figures", "expenses_count") ]

    get "#{URL}/by-name", params: { name: "brico exemple" }
    assert_equal @brico.id, JSON.parse(response.body).dig("supplier", "contact_id")

    get "#{URL}/by-name", params: { name: " " }
    assert_response :unprocessable_content
  end

  # ── Ce que montrait la page v1 d'un fournisseur (`administratio/suppliers#show`, redirigée vers le tiroir) ──

  def record_sheet(path, params = {})
    get "#{URL}/#{path}", params: params
    assert_response :success
    JSON.parse(response.body)["supplier"]
  end

  def revenue(contact:, euros: 50, date: Date.new(2026, 4, 2), status: "received")
    @hub.revenues.create!(name: "Remboursement", contact: contact, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status, date: date, structure: @asbl)
  end

  test "la fiche rassemble les dépenses du contact ET celles de son nom tapé, avec ses recettes, par année" do
    expense(contact: @brico, euros: 100, date: Date.new(2026, 3, 10))
    expense(supplier: "brico exemple ", euros: 100, date: Date.new(2025, 6, 1))
    expense(supplier: "Google", euros: 7)
    revenue(contact: @brico)

    f = record_sheet(@brico.id, fiscal_year: "all")
    assert_equal "both", f.dig("role", "key")
    assert_equal [ 24_200, 2, 5_000, 1 ], f["figures"].values_at("expenses_incl_vat", "expenses_count", "revenues_incl_vat", "revenues_count")
    assert_equal({ "expenses" => 2, "revenues" => 1 }, f["records_total"])
    assert_equal %w[depense depense recette].sort, f["records"].map { _1["type"] }.sort
    assert_equal 3, f["records"].size, "la pièce d'un autre fournisseur n'entre pas"
    p = f["by_period"]
    assert_equal [ "annee", nil, %w[2026 2025] ], [ p["mode"], p["year"], p["rows"].map { _1["period"] } ]
    assert_equal [ 2026, 2025 ], f["years"]
    row2026 = p["rows"].first
    assert_equal [ 10_000, 2_100, 12_100, 1, 5_000 ], row2026.values_at("expenses_excl_vat", "expenses_vat", "expenses_incl_vat", "expenses_count", "revenues_incl_vat")
    assert_equal [ 20_000, 4_200, 24_200, 5_000, 3 ], p["total"].values_at("expenses_excl_vat", "expenses_vat", "expenses_incl_vat", "revenues_incl_vat", "records")
  end

  test "un exercice choisi restreint les chiffres et passe au détail par trimestre" do
    expense(contact: @brico, euros: 100, date: Date.new(2026, 3, 10))
    expense(contact: @brico, euros: 40, date: Date.new(2026, 8, 10))
    expense(contact: @brico, euros: 100, date: Date.new(2025, 6, 1))

    f = record_sheet(@brico.id, fiscal_year: 2026)
    assert_equal 2, f["records"].size
    assert_equal [ "trimestre", 2026, %w[T3 T1] ], [ f.dig("by_period", "mode"), f.dig("by_period", "year"), f.dig("by_period", "rows").map { _1["period"] } ]
    assert_equal [ 2026, 2025 ], f["years"], "les années du fournisseur restent toutes proposées"
  end

  test "à payer compte toutes les périodes, et les pièces sans justificatif se comptent" do
    expense(contact: @brico, euros: 100, status: "ready_for_payment", date: Date.new(2024, 1, 5))
    f = record_sheet(@brico.id, fiscal_year: 2026)
    assert_equal [ 12_100, 1 ], f["figures"].values_at("to_pay", "without_receipt")
    assert_equal 0, f["figures"]["expenses_count"], "la période choisie ne porte aucune pièce"
    assert_empty f["records"]
  end

  test "les indicateurs d'aujourd'hui ont leur nombre et leur lien vers la liste, sur toutes les périodes" do
    expense(contact: @brico, euros: 100, status: "ready_for_payment", date: Date.new(2024, 1, 5))
    expense(contact: @brico, euros: 50, status: "paid", date: Date.new(2026, 2, 5))
    f = record_sheet(@brico.id, fiscal_year: 2026)
    assert_equal 1, f["figures"]["to_pay_count"]
    to_pay = URI.parse(f.dig("links", "to_pay"))
    assert_equal "/app/administration/expenses", to_pay.path
    q = Rack::Utils.parse_query(to_pay.query)
    assert_equal [ "Brico Exemple", "all", "ready_for_payment" ], q.values_at("q", "fiscal_year", "status")
    without = Rack::Utils.parse_query(URI.parse(f.dig("links", "without_receipt")).query)
    assert_equal [ "Brico Exemple", "all", "missing" ], without.values_at("q", "fiscal_year", "receipt")
  end

  test "les chiffres de la période portent aussi le HT des dépenses et des recettes (pour « dont TVA » et « HTVA »)" do
    expense(contact: @brico, euros: 100, date: Date.new(2026, 3, 10))
    revenue(contact: @brico, euros: 50, date: Date.new(2026, 4, 2))
    f = record_sheet(@brico.id, fiscal_year: 2026)
    assert_equal 10_000, f["figures"]["expenses_excl_vat"]
    assert_equal [ 5_000, 5_000 ], f["figures"].values_at("revenues_excl_vat", "revenues_incl_vat")
    assert_equal 2_100, f["figures"]["expenses_incl_vat"] - f["figures"]["expenses_excl_vat"], "« dont TVA » se déduit du TTC et du HT"
  end

  test "un contact sans téléphone : la facturation le rend nul" do
    @brico.update!(phone: "")
    assert_nil record_sheet(@brico.id).dig("billing", "phone")
  end

  test "la répartition HTVA : par pôle (une dépense sur deux pôles se partage), par catégorie" do
    academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    design = @hub.poles.create!(label: "Design", canonical_key: "design", position: 1, enabled: true)
    @hub.expenses.create!(name: "Partagée", supplier_contact: @brico, amount_excl_vat_euros: "100", vat_rate: "21", status: "paid", payment_type: "bank_transfer",
                          invoice_date: Date.new(2026, 3, 1), category: "Logiciels", pole_ids: [ academy.id, design.id ], structure: @asbl)
    expense(contact: @brico, euros: 30, date: Date.new(2026, 3, 2)) # sans pôle ni catégorie

    r = record_sheet(@brico.id, fiscal_year: "all")["breakdown"]
    assert_equal({ "Academy" => [ 5_000, 1 ], "Design" => [ 5_000, 1 ], "Sans pôle" => [ 3_000, 1 ] },
                 r["by_pole"].to_h { [ _1["label"], _1.values_at("cents", "nb") ] })
    assert_equal "Sans pôle", r["by_pole"].last["label"], "le plus léger en dernier"
    assert_nil r["by_pole"].find { _1["label"] == "Sans pôle" }["pole_id"]
    assert_match(/\A#[0-9a-f]{6}\z/, r["by_pole"].first["color"])
    assert_equal [ [ "Logiciels", 10_000, 1 ], [ "Sans catégorie", 3_000, 1 ] ], r["by_category"].map { _1.values_at("label", "cents", "nb") }
  end

  test "la répartition par catégorie ne garde que les six plus lourdes, comme la page v1" do
    8.times { |i| @hub.expenses.create!(name: "P#{i}", supplier_contact: @brico, amount_excl_vat_euros: (10 + i).to_s, vat_rate: "0", status: "paid", payment_type: "bank_transfer",
                                        invoice_date: Date.new(2026, 3, 1), category: "Catégorie #{i}", structure: @asbl) }
    cats = record_sheet(@brico.id, fiscal_year: "all").dig("breakdown", "by_category")
    assert_equal 6, cats.size
    assert_equal "Catégorie 7", cats.first["label"]
  end

  test "toutes les pièces sont portées (jusqu'à 100 par sorte, comme la page v1), le lien mène à la liste filtrée" do
    9.times { |i| expense(contact: @brico, euros: 1 + i, date: Date.new(2026, 1, 1) + i) }
    f = record_sheet(@brico.id, fiscal_year: "all")
    assert_equal 9, f["records"].size, "plus seulement les 8 dernières"
    assert_equal 9, f.dig("records_total", "expenses")
    assert_match %r{\A/app/administration/expenses\?.*q=Brico\+Exemple}, f.dig("links", "expenses")
    assert_match(/fiscal_year=all/, f.dig("links", "expenses"))
  end

  test "les mouvements à son nom qui attendent une pièce sont proposés au rapprochement, ceux qui soldent ses pièces sont rapprochés" do
    account = @hub.cash_accounts.create!(name: "Triodos", kind: "bank")
    a = account.transactions.create!(date: Date.new(2026, 3, 11), amount_cents: -12_100, counterpart: "BRICO EXEMPLE, SPRL", memo: "Facture 12", source: "manual", status: "unmatched")
    account.transactions.create!(date: Date.new(2026, 3, 11), amount_cents: -500, counterpart: "Boulangerie", source: "manual", status: "unmatched")
    expense(contact: @brico, date: Date.new(2026, 3, 10))

    m = record_sheet(@brico.id, fiscal_year: "all")["transactions"]
    assert_equal 1, m.dig("to_reconcile", "total")
    row = m.dig("to_reconcile", "rows").sole
    assert_equal [ a.id, "2026-03-11", "BRICO EXEMPLE, SPRL", "Facture 12", "Triodos", -12_100 ],
                 row.values_at("id", "date", "counterpart", "label", "account", "amount_cents")
    assert_match %r{\A/app/administration/reconciliation\?.*record=#{a.id}}, row["url"]
    assert_equal 0, m.dig("reconciled", "total")

    # Rapproché : le mouvement qui solde une pièce de la période passe dans l'autre colonne.
    ex = @hub.expenses.order(:id).last
    soldant = account.transactions.create!(date: Date.new(2026, 3, 12), amount_cents: -12_100, counterpart: "Virement", source: "manual", status: "unmatched")
    soldant.update_columns(status: "matched", reconciled_document_type: "Expense", reconciled_document_id: ex.id)
    m = record_sheet(@brico.id, fiscal_year: "all")["transactions"]
    assert_equal [ soldant.id ], m.dig("reconciled", "rows").map { _1["id"] }
  end

  test "les mouvements d'un autre hub ne se montrent jamais" do
    account = @other_hub.cash_accounts.create!(name: "Ailleurs", kind: "bank")
    account.transactions.create!(date: Date.new(2026, 3, 11), amount_cents: -100, counterpart: "BRICO EXEMPLE", source: "manual", status: "unmatched")
    expense(contact: @brico)
    assert_equal 0, record_sheet(@brico.id, fiscal_year: "all").dig("transactions", "to_reconcile", "total")
  end

  test "un nom tapé sans contact : fiche sans facturation, répartition et mouvements portés aussi" do
    expense(supplier: "SNCB", euros: 20)
    f = record_sheet("by-name", name: "sncb", fiscal_year: "all")
    assert_nil f["billing"]
    assert_equal [ 1, 1 ], [ f["records"].size, f.dig("by_period", "rows").size ]
    assert_equal 2_000, f.dig("breakdown", "by_pole").sole["cents"]
  end

  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  test "modifier la fiche de facturation : les champs de la v1, un autre ignoré, jamais un contact d'un autre hub" do
    patch "#{URL}/#{@brico.id}", params: { contact: { vat_number: " BE 0123.456.749 ", email: "factures@brico.exemple.org", city: "Namur",
                                                      street: " ", hub_id: @other_hub.id, kind: "person" } },
                                 as: :json, headers: SAME_ORIGIN
    assert_response :success
    @brico.reload
    assert_equal [ "factures@brico.exemple.org", "Namur", "", @hub.id, "organisation" ], [ @brico.email, @brico.city, @brico.street.to_s, @brico.hub_id, @brico.kind ]
    f = response.parsed_body["supplier"]
    assert_equal "factures@brico.exemple.org", f.dig("contact", "email")
    assert_equal @brico.vat_number, f.dig("billing", "vat_number")

    # Un n° de TVA invalide est refusé comme en v1, avec le message du champ.
    vat = @brico.reload.vat_number
    patch "#{URL}/#{@brico.id}", params: { contact: { vat_number: "BE0123456700" } }, as: :json, headers: SAME_ORIGIN
    assert_response :unprocessable_content
    assert_equal "invalid", response.parsed_body.dig("error", "code")
    assert response.parsed_body.dig("error", "fields", "vat_number").present?
    assert_equal vat, @brico.reload.vat_number

    other = @other_hub.contacts.create!(kind: "organisation", organisation_name: "Ailleurs")
    patch "#{URL}/#{other.id}", params: { contact: { email: "x@exemple.org" } }, as: :json, headers: SAME_ORIGIN
    assert_response :not_found
    assert_nil other.reload.email

    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    patch "#{URL}/#{@brico.id}", params: { contact: { city: "Liège" } }, as: :json, headers: SAME_ORIGIN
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
    patch "#{URL}/#{@brico.id}", params: { contact: { city: "Namur" } }, as: :json, headers: SAME_ORIGIN
    assert_response :forbidden
    assert_equal "impersonation_refused", response.parsed_body.dig("error", "code")
    assert_equal "Liège", @brico.reload.city
  end

  # ── Règles de la page v1 `administratio/suppliers#index` (retirée au profit de l'écran React) ──
  # Le test d'intégration de la v1 lisait le HTML ; chaque règle est prouvée ici sur la donnée que l'écran lit.

  def revenue(contact:, euros: 50, date: Date.new(2026, 4, 2))
    @hub.revenues.create!(name: "Vente", contact: contact, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: "received", date: date, structure: @asbl)
  end

  test "le répertoire regroupe le contact et son nom tapé, le plus lourd en tête, et la recherche le filtre" do
    notion = @hub.contacts.create!(kind: "organisation", organisation_name: "Notion Labs")
    expense(contact: notion, euros: 10)
    expense(supplier: "Notion Labs", euros: 10)
    expense(supplier: "Google", euros: 5)
    l = read(fiscal_year: "all")
    assert_equal [ "Notion Labs", "Google" ], l["rows"].map { _1["name"] }
    assert_equal [ 2_000, 500 ], l["rows"].map { _1["expenses"] }, "montants HTVA, les deux pièces de Notion sur une seule ligne"
    assert_equal [ "Google" ], read(fiscal_year: "all", q: "goog")["rows"].map { _1["name"] }
  end

  test "montants HTVA, pied de totaux, et chaque tri de colonne (depenses, recettes, a_payer, derniere)" do
    ana = @hub.contacts.create!(kind: "person", first_name: "Ana", last_name: "Client")
    notion = @hub.contacts.create!(kind: "organisation", organisation_name: "Notion Labs")
    expense(contact: notion, euros: 100, date: Date.new(2026, 3, 10)) # 121 TTC
    expense(supplier: "Google", euros: 30, status: "ready_for_payment", date: Date.new(2026, 5, 1))
    revenue(contact: ana, euros: 60, date: Date.new(2026, 6, 1))

    l = read(fiscal_year: "all")
    assert_equal "Notion Labs", l["rows"].first["name"]
    assert_equal 10_000, l["rows"].first["expenses"], "HTVA, jamais le TTC"
    assert_equal({ "expenses" => 13_000, "revenues" => 6_000, "to_pay" => 3_630 }, l["totals"])
    names = ->(**filters) { read(fiscal_year: "all", **filters)["rows"].map { _1["name"] } }
    assert_equal [ "Ana Client", "Google", "Notion Labs" ], names.call(sort: "depenses", direction: "asc")
    assert_equal "Ana Client", names.call(sort: "recettes").first
    assert_equal "Google", names.call(sort: "a_payer").first
    assert_equal [ "Ana Client", "Google", "Notion Labs" ], names.call(sort: "derniere")
    assert_equal [ "Notion Labs", "Google", "Ana Client" ], names.call(sort: "derniere", direction: "asc")
    assert_equal [ "latest", "desc" ], read(fiscal_year: "all", sort: "derniere")["filters"].values_at("sort_order", "direction")
  end

  test "le filtre rôles accepte plusieurs rôles à la fois, un rôle inconnu ne filtre rien" do
    ana = @hub.contacts.create!(kind: "person", first_name: "Ana", last_name: "Client")
    notion = @hub.contacts.create!(kind: "organisation", organisation_name: "Notion Labs")
    expense(supplier: "Google")
    revenue(contact: ana)
    expense(contact: notion)
    revenue(contact: notion)
    assert_equal [ "Ana Client" ], read(fiscal_year: "all", roles: [ "client" ])["rows"].map { _1["name"] }
    l = read(fiscal_year: "all", roles: %w[client les_deux])
    assert_equal 2, l["total"]
    assert_equal %w[client both], l.dig("filters", "roles")
    assert_equal 3, read(fiscal_year: "all", roles: [ "inconnu" ])["total"]
  end

  test "membre cotisant et portefeuille Semos, lus pour chaque contact" do
    member = members(:one_member)
    ana = @hub.contacts.create!(kind: "person", first_name: "Ana", last_name: "Membre", email: " #{member.email.upcase} ")
    notion = @hub.contacts.create!(kind: "organisation", organisation_name: "Notion Labs")
    revenue(contact: ana)
    expense(contact: notion)
    membership = @hub.member_enrollments.find_by(member: member) || @hub.member_enrollments.create!(member: member, status: "active")
    finish = Date.current + 300
    membership.membership_fees.create!(hub: @hub, starts_on: Date.current - 30, ends_on: finish, amount_cents: 2000, source: "paid_manual", status: "paid")
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
    wallet = SemosAccount.wallet_of(member) || SemosAccount.create!(hub: @hub, kind: "member", member: member)
    Semos::Ledger.post!(debit: SemosAccount.system!(@hub, :emission), credit: wallet, amount_cents: 750, kind: "volunteer_grant")

    rows = -> { read(fiscal_year: "all")["rows"].index_by { _1["name"] } }
    assert_equal [ { "state" => "en_ordre", "until_date" => finish.iso8601 }, 750 ], rows.call["Ana Membre"].values_at("member", "semos")
    assert_equal [ nil, nil ], rows.call["Notion Labs"].values_at("member", "semos")

    membership.membership_fees.update_all(ends_on: Date.current - 1)
    assert_equal "echue", rows.call["Ana Membre"].dig("member", "state")
  end

  test "sans pagination : tout le répertoire, totaux en pied, colonnes choisies par personne" do
    expense(contact: @brico, euros: 100, status: "ready_for_payment")
    105.times { |i| expense(supplier: "Fournisseur #{i}", euros: 1) }
    l = read(fiscal_year: "all")
    assert_equal [ 106, 106, false ], [ l["total"], l["rows"].size, l["truncated"] ]
    assert_equal({ "expenses" => 20_500, "revenues" => 0, "to_pay" => 12_100 }, l["totals"])

    order = %w[vat_number name] + (Administratio::TableColumns::TABLES["suppliers"][:columns] - %w[vat_number name])
    patch "/api/v1/my/administration/columns/suppliers", params: { order: order, hidden: %w[name semos] }, as: :json, headers: { "Origin" => "http://www.example.com" }
    assert_response :success
    c = read(fiscal_year: "all")["columns"]
    assert_equal order, c["order"]
    assert_equal [ "semos" ], c["hidden"], "le libellé ne se masque pas"
  end

  test "l'OpenAPI décrit le répertoire et la fiche" do
    get "/api/v1/openapi.json"
    paths = JSON.parse(response.body)["paths"]
    assert_match(/no(ne)? per row/, paths.dig("/my/administration/suppliers", "get", "summary"))
    assert paths.dig("/my/administration/suppliers/{id}", "get")
    assert paths.dig("/my/administration/suppliers/{id}", "patch")
    assert paths.dig("/my/administration/suppliers/by-name", "get")
  end
end
