require "test_helper"

# v2 : la liste des Dépenses d'Administratif (`GET /api/v1/my/administration/expenses`),
# sa fiche pour le tiroir et les colonnes choisies par personne. Les mêmes
# filtres, comptes et totaux que l'écran v1 `/administratio/expenses`, la même
# garde (grant `administratio` du hub courant), rien d'un autre hub.
class ApiMyAdministrationExpensesTest < ActionDispatch::IntegrationTest
  URL = "/api/v1/my/administration/expenses".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @asbl = structures(:semisto_asbl)
    @yggdrasil = structures(:yggdrasil)
  end

  teardown { Administratio::ExpensesView.cap = Administratio::ExpensesView::CAP }

  def expense(name, euros, status: "paid", date: Date.current, structure: @asbl, **attrs)
    @hub.expenses.create!(name: name, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status,
                          payment_type: "bank_transfer", invoice_date: date, structure: structure, **attrs)
  end

  SAME_ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  def read(params = {})
    get URL, params: params
    assert_response :success
    JSON.parse(response.body)["administration_expenses"]
  end

  test "sans le grant administratio : 403 sur la liste, la fiche et les colonnes" do
    record = expense("Facture", 10)
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
    get "#{URL}/#{record.id}"
    assert_response :forbidden
    patch "/api/v1/my/administration/columns/expenses", params: { order: [ "name" ], hidden: [] }, as: :json, headers: SAME_ORIGIN
    assert_response :forbidden
  end

  test "la liste : rangées, onglets comptés dans le filtre, totaux sur tout le filtre, coquille" do
    expense("Plants de haie", 120, status: "ready_for_payment", supplier: "Pépinière Exemple")
    expense("Papeterie", 30, status: "paid")
    expense("L'an passé", 999, date: Date.new(Date.current.year - 1, 6, 1))
    l = read
    assert_equal [ "Plants de haie", "Papeterie" ].sort, l["rows"].map { |r| r["name"] }.sort
    assert_equal [ 2, 1, 0, 0, 1 ], l["tabs"].map { |o| o["number"] }
    assert_equal 15_000, l.dig("totals", "total_incl_vat")
    assert_equal 2, l["total"]
    assert_not l["truncated"]
    plants = l["rows"].find { |r| r["name"] == "Plants de haie" }
    assert_equal({ "key" => "ready_for_payment", "label" => "À payer" }, plants["status"])
    assert_equal "Pépinière Exemple", plants.dig("supplier", "name")
    assert_equal "Virement", plants["payment_type"]
    assert_equal "manquant", plants.dig("record", "state"), "à payer, donc numérotée : il faut un justificatif"
    assert_equal "/app/administration", l.dig("bar", "home", "url")
    assert_includes l.dig("columns", "order"), "supplier"
    assert_includes l.dig("columns", "hidden"), "amount_excl_vat"
    assert_equal "Fournisseur", l.dig("columns", "labels", "supplier")

    to_pay = read(status: "ready_for_payment")
    assert_equal [ "Plants de haie" ], to_pay["rows"].map { |r| r["name"] }
    assert_equal 12_000, to_pay.dig("totals", "total_incl_vat")
    assert_equal 2, to_pay["tabs"].first["number"], "les onglets ne bougent pas avec le statut"
  end

  test "les filtres de la v1 : recherche, montant (virgule et milliers), sans justificatif, structure" do
    expense("Grosse facture", 12_345.67)
    numbered = expense("Sans pièce", 40)
    expense("Autre structure", 5, structure: @yggdrasil)
    assert numbered.reload.numbered?, "une dépense payée est numérotée"

    assert_equal [ "Grosse facture" ], read(q: "Grosse")["rows"].map { |r| r["name"] }
    l = read(amount_min: "12.345,67", amount_max: "20 000")
    assert_equal [ "Grosse facture" ], l["rows"].map { |r| r["name"] }
    assert_equal 1_234_567, l.dig("filters", "min_amount")
    assert l.dig("filters", "active")

    without = read(receipt: "missing")
    assert_includes without["rows"].map { |r| r["name"] }, "Sans pièce"
    assert_equal "manquant", without["rows"].find { |r| r["name"] == "Sans pièce" }.dig("record", "state")
    assert_equal without["total"], without.dig("filters", "without_receipt")

    assert_equal [ "Autre structure" ], read(structure_id: @yggdrasil.id)["rows"].map { |r| r["name"] }
    elsewhere = hubs(:catalunya).structures.create!(name: "Ailleurs ASBL")
    assert_equal 3, read(structure_id: elsewhere.id)["total"], "une structure d'un autre hub ne filtre rien"
  end

  test "le pôle, « sans pôle », et le trimestre de l'exercice" do
    pole = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    expense("Avec pôle", 10).tap { |e| e.update!(pole_ids: [ pole.id ]) }
    expense("Sans pôle", 20)
    l = read(pole_id: pole.id)
    assert_equal [ "Avec pôle" ], l["rows"].map { |r| r["name"] }
    assert_equal [ "Pépinière-école" ], l["rows"].first["poles"].map { |p| p["name"] }
    assert_equal [ "Sans pôle" ], read(pole_id: "aucun")["rows"].map { |r| r["name"] }
    assert_includes l.dig("filters", "options", "poles").map { |p| p["key"] }, "none"

    key = VatReturn::Quarter.of(Date.current).key
    assert_equal key, read(quarter: key).dig("filters", "quarter")
  end

  test "au-delà du plafond, la liste s'arrête et le dit ; les totaux portent sur tout le filtre" do
    3.times { |i| expense("Pièce #{i}", 10) }
    Administratio::ExpensesView.cap = 2
    l = read
    assert_equal 2, l["rows"].size
    assert_equal 3, l["total"]
    assert l["truncated"]
    assert_equal 3_000, l.dig("totals", "total_incl_vat")
  end

  test "la fiche : montants, dates, justificatifs ; une dépense d'un autre hub est introuvable" do
    record = expense("Plants de haie", 100, supplier: "Pépinière Exemple")
    record.documents.attach(io: StringIO.new("%PDF"), filename: "facture.pdf", content_type: "application/pdf")
    get "#{URL}/#{record.id}"
    assert_response :success
    f = JSON.parse(response.body)["expense"]
    assert_equal [ "Plants de haie", 10_000, "Payée" ], [ f["label"], f["ttc_cents"], f.dig("status", "label") ]
    assert_equal [ "facture.pdf" ], f["receipts"].map { |j| j["name"] }
    assert_equal "/app/administration/expenses?mode=edit&record=#{record.id}", f.dig("links", "edit")
    assert_equal "/app/administration/expenses?record=#{record.id}", f.dig("links", "page")
    assert_equal @asbl.name, f["structure"]

    elsewhere = hubs(:catalunya).expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "5", vat_rate: "0", status: "planned",
                                                 payment_type: "bank_transfer", invoice_date: Date.current)
    get "#{URL}/#{elsewhere.id}"
    assert_response :not_found
  end

  test "les colonnes : retenues par personne, inconnues ignorées, retour au défaut" do
    # L'écran envoie toujours l'ordre complet.
    order = %w[name] + (Administratio::TableColumns::TABLES.dig("expenses", :columns) - %w[name]) + %w[bidon]
    patch "/api/v1/my/administration/columns/expenses", params: { order: order, hidden: %w[date name] }, as: :json, headers: SAME_ORIGIN
    assert_response :success
    c = JSON.parse(response.body)["columns"]
    assert_equal %w[name date], c["order"].first(2)
    assert_equal [ "date" ], c["hidden"], "le libellé ne se masque pas"
    assert_not c["default"]
    assert_equal %w[name date], read.dig("columns", "order").first(2)

    delete "/api/v1/my/administration/columns/expenses", as: :json, headers: SAME_ORIGIN
    assert_response :success
    assert JSON.parse(response.body).dig("columns", "default")
    patch "/api/v1/my/administration/columns/inconnue", params: { order: [] }, as: :json, headers: SAME_ORIGIN
    assert_response :not_found
  end

  test "lire un montant saisi" do
    c = ->(t) { Administratio::ExpensesView.cents(t) }
    assert_equal 1_234_567, c.call("12.345,67")
    assert_equal 123_456, c.call("1 234,56 €")
    assert_equal 9_950, c.call("99.5")
    assert_nil c.call("douze")
  end
end
