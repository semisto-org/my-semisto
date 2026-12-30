require "test_helper"

# v2 : la liste des Dépenses d'Administratif (`GET /api/v1/my/administration/expenses`),
# sa fiche pour le tiroir et les colonnes choisies par personne. Les mêmes
# filtres, comptes et totaux que l'écran v1 `/administratio/expenses`, la même
# garde (grant `administratio` du hub courant), rien d'un autre hub.
class ApiMyAdministratifDepensesTest < ActionDispatch::IntegrationTest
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

  teardown { Administratio::DepensesVue.plafond = Administratio::DepensesVue::PLAFOND }

  def depense(name, euros, status: "paid", date: Date.current, structure: @asbl, **attrs)
    @hub.expenses.create!(name: name, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status,
                          payment_type: "bank_transfer", invoice_date: date, structure: structure, **attrs)
  end

  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  def lire(params = {})
    get URL, params: params
    assert_response :success
    JSON.parse(response.body)["administratif_depenses"]
  end

  test "sans le grant administratio : 403 sur la liste, la fiche et les colonnes" do
    record = depense("Facture", 10)
    InterfaceGrant.where(user: @user, interface: "administratio").delete_all
    get URL
    assert_response :forbidden
    get "#{URL}/#{record.id}"
    assert_response :forbidden
    patch "/api/v1/my/administration/columns/expenses", params: { order: [ "name" ], hidden: [] }, as: :json, headers: MEME_ORIGINE
    assert_response :forbidden
  end

  test "la liste : rangées, onglets comptés dans le filtre, totaux sur tout le filtre, coquille" do
    depense("Plants de haie", 120, status: "ready_for_payment", supplier: "Pépinière Exemple")
    depense("Papeterie", 30, status: "paid")
    depense("L'an passé", 999, date: Date.new(Date.current.year - 1, 6, 1))
    l = lire
    assert_equal [ "Plants de haie", "Papeterie" ].sort, l["lignes"].map { |r| r["name"] }.sort
    assert_equal [ 2, 1, 0, 0, 1 ], l["onglets"].map { |o| o["nombre"] }
    assert_equal 15_000, l.dig("totaux", "total_incl_vat")
    assert_equal 2, l["total"]
    assert_not l["tronque"]
    plants = l["lignes"].find { |r| r["name"] == "Plants de haie" }
    assert_equal({ "cle" => "ready_for_payment", "libelle" => "À payer" }, plants["status"])
    assert_equal "Pépinière Exemple", plants.dig("supplier", "nom")
    assert_equal "Virement", plants["payment_type"]
    assert_equal "manquant", plants.dig("piece", "etat"), "à payer, donc numérotée : il faut un justificatif"
    assert_equal "/app/administration", l.dig("barre", "accueil", "url")
    assert_includes l.dig("colonnes", "ordre"), "supplier"
    assert_includes l.dig("colonnes", "masquees"), "amount_excl_vat"
    assert_equal "Fournisseur", l.dig("colonnes", "libelles", "supplier")

    to_pay = lire(status: "ready_for_payment")
    assert_equal [ "Plants de haie" ], to_pay["lignes"].map { |r| r["name"] }
    assert_equal 12_000, to_pay.dig("totaux", "total_incl_vat")
    assert_equal 2, to_pay["onglets"].first["nombre"], "les onglets ne bougent pas avec le statut"
  end

  test "les filtres de la v1 : recherche, montant (virgule et milliers), sans justificatif, structure" do
    depense("Grosse facture", 12_345.67)
    numbered = depense("Sans pièce", 40)
    depense("Autre structure", 5, structure: @yggdrasil)
    assert numbered.reload.numbered?, "une dépense payée est numérotée"

    assert_equal [ "Grosse facture" ], lire(q: "Grosse")["lignes"].map { |r| r["name"] }
    l = lire(montant_min: "12.345,67", montant_max: "20 000")
    assert_equal [ "Grosse facture" ], l["lignes"].map { |r| r["name"] }
    assert_equal 1_234_567, l.dig("filtres", "montant_min")
    assert l.dig("filtres", "actifs")

    without = lire(justificatif: "manquant")
    assert_includes without["lignes"].map { |r| r["name"] }, "Sans pièce"
    assert_equal "manquant", without["lignes"].find { |r| r["name"] == "Sans pièce" }.dig("piece", "etat")
    assert_equal without["total"], without.dig("filtres", "sans_justificatif")

    assert_equal [ "Autre structure" ], lire(structure_id: @yggdrasil.id)["lignes"].map { |r| r["name"] }
    elsewhere = hubs(:catalunya).structures.create!(name: "Ailleurs ASBL")
    assert_equal 3, lire(structure_id: elsewhere.id)["total"], "une structure d'un autre hub ne filtre rien"
  end

  test "le pôle, « sans pôle », et le trimestre de l'exercice" do
    pole = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    depense("Avec pôle", 10).tap { |e| e.update!(pole_ids: [ pole.id ]) }
    depense("Sans pôle", 20)
    l = lire(pole_id: pole.id)
    assert_equal [ "Avec pôle" ], l["lignes"].map { |r| r["name"] }
    assert_equal [ "Pépinière-école" ], l["lignes"].first["poles"].map { |p| p["nom"] }
    assert_equal [ "Sans pôle" ], lire(pole_id: "aucun")["lignes"].map { |r| r["name"] }
    assert_includes l.dig("filtres", "options", "poles").map { |p| p["cle"] }, "none"

    key = VatReturn::Quarter.of(Date.current).key
    assert_equal key, lire(quarter: key).dig("filtres", "quarter")
  end

  test "au-delà du plafond, la liste s'arrête et le dit ; les totaux portent sur tout le filtre" do
    3.times { |i| depense("Pièce #{i}", 10) }
    Administratio::DepensesVue.plafond = 2
    l = lire
    assert_equal 2, l["lignes"].size
    assert_equal 3, l["total"]
    assert l["tronque"]
    assert_equal 3_000, l.dig("totaux", "total_incl_vat")
  end

  test "la fiche : montants, dates, justificatifs ; une dépense d'un autre hub est introuvable" do
    record = depense("Plants de haie", 100, supplier: "Pépinière Exemple")
    record.documents.attach(io: StringIO.new("%PDF"), filename: "facture.pdf", content_type: "application/pdf")
    get "#{URL}/#{record.id}"
    assert_response :success
    f = JSON.parse(response.body)["depense"]
    assert_equal [ "Plants de haie", 10_000, "Payée" ], [ f["libelle"], f["ttc_cents"], f.dig("statut", "libelle") ]
    assert_equal [ "facture.pdf" ], f["justificatifs"].map { |j| j["nom"] }
    assert_equal "/app/administration/expenses?mode=edit&record=#{record.id}", f.dig("liens", "modifier")
    assert_equal "/app/administration/expenses?record=#{record.id}", f.dig("liens", "page")
    assert_equal @asbl.name, f["structure"]

    elsewhere = hubs(:catalunya).expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "5", vat_rate: "0", status: "planned",
                                                 payment_type: "bank_transfer", invoice_date: Date.current)
    get "#{URL}/#{elsewhere.id}"
    assert_response :not_found
  end

  test "les colonnes : retenues par personne, inconnues ignorées, retour au défaut" do
    # L'écran envoie toujours l'ordre complet.
    order = %w[name] + (Administratio::TableColumns::TABLES.dig("expenses", :columns) - %w[name]) + %w[bidon]
    patch "/api/v1/my/administration/columns/expenses", params: { order: order, hidden: %w[date name] }, as: :json, headers: MEME_ORIGINE
    assert_response :success
    c = JSON.parse(response.body)["colonnes"]
    assert_equal %w[name date], c["ordre"].first(2)
    assert_equal [ "date" ], c["masquees"], "le libellé ne se masque pas"
    assert_not c["defaut"]
    assert_equal %w[name date], lire.dig("colonnes", "ordre").first(2)

    delete "/api/v1/my/administration/columns/expenses", as: :json, headers: MEME_ORIGINE
    assert_response :success
    assert JSON.parse(response.body).dig("colonnes", "defaut")
    patch "/api/v1/my/administration/columns/inconnue", params: { order: [] }, as: :json, headers: MEME_ORIGINE
    assert_response :not_found
  end

  test "lire un montant saisi" do
    c = ->(t) { Administratio::DepensesVue.cents(t) }
    assert_equal 1_234_567, c.call("12.345,67")
    assert_equal 123_456, c.call("1 234,56 €")
    assert_equal 9_950, c.call("99.5")
    assert_nil c.call("douze")
  end
end
