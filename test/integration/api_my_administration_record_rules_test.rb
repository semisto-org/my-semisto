require "test_helper"

# v2 : les règles des listes et des fiches de Dépenses et de Recettes que les pages
# v1 prouvaient en lisant leur HTML (et qui redirigent maintenant vers React), prouvées
# ici sur l'API qui nourrit l'écran : rapprochements, taux multiples, pôles, onglets,
# exercice, recherche, montants, ventilation, fiche. Les gestes d'écriture et les
# cellules sont prouvés par `api_my_administratif_*_test.rb`.
class ApiMyAdministrationRecordRulesTest < ActionDispatch::IntegrationTest
  EXPENSES = "/api/v1/my/administration/expenses".freeze
  REVENUES = "/api/v1/my/administration/revenues".freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    InterfaceGrant.create!(user: @user, interface: "administratio", hub: @hub)
    @account = CashAccount.create!(hub: @hub, name: "Compte courant", kind: "bank")
    @expense = @hub.expenses.create!(name: "Terreau bio 40L", supplier: "Delbard", amount_excl_vat_euros: "100", vat_rate: "21",
                                     category: "Matériel", status: "processing", payment_type: "bank_transfer",
                                     invoice_date: [ Date.current - 3, Date.current.beginning_of_year ].max, expense_type: "merchandise")
  end

  def expenses(params = {}) = read(EXPENSES, "administration_expenses", params)
  def revenues(params = {}) = read(REVENUES, "administration_revenues", params)

  def read(url, key, params)
    get url, params: params
    assert_response :success
    JSON.parse(response.body)[key]
  end

  def names(list) = list["rows"].map { _1["name"] }

  def reconcile(record, cents, memo, account: @account)
    tx = account.transactions.create!(amount_cents: cents, date: Date.current, source: "manual", memo: memo, currency: "EUR")
    tx.reconcile_with!(record)
    tx
  end

  def revenue(name, euros: 10, status: "confirmed", pole: nil, **attrs)
    @hub.revenues.create!(name: name, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status, payment_method: "bank_transfer",
                          date: Date.current, pole: pole, **attrs)
  end

  def expense(name, euros: 10, status: "processing", date: Date.current, **attrs)
    @hub.expenses.create!(name: name, amount_excl_vat_euros: euros.to_s, vat_rate: "0", status: status, payment_type: "bank_transfer",
                          invoice_date: date, **attrs)
  end

  # ── Rapprochements ─────────────────────────────────────────────────────────
  test "une pièce non rapprochée n'a ni mouvement ni compte ; un mouvement donne un compte, deux donnent le nombre" do
    row = expenses["rows"].find { _1["id"] == @expense.id }
    assert_equal [ 0, [] ], [ row["reconciliations"], row["accounts"] ]

    reconcile(@expense, -5_000, "ACOMPTE 1")
    row = expenses["rows"].find { _1["id"] == @expense.id }
    assert_equal 1, row["reconciliations"]
    assert_equal [ "Compte courant" ], row["accounts"].map { _1["name"] }

    reconcile(@expense, -7_100, "SOLDE")
    assert_equal 2, expenses["rows"].find { _1["id"] == @expense.id }["reconciliations"]
  end

  test "le logo du compte rapproché est celui de la banque ou de Stripe, pour les dépenses comme pour les recettes" do
    triodos = CashAccount.create!(hub: @hub, name: "Triodos", kind: "bank")
    stripe = CashAccount.create!(hub: @hub, name: "Stripe", kind: "bank")
    reconcile(@expense, -12_100, "DELBARD", account: triodos)
    assert_equal [ "triodos" ], expenses["rows"].find { _1["id"] == @expense.id }["accounts"].map { _1["logo"] }

    by_stripe = revenue("Inscription Stripe", euros: 50, status: "received")
    by_bank = revenue("Virement commune", euros: 300, status: "received")
    without = revenue("Pas encore payée", euros: 80)
    reconcile(by_stripe, 5_000, "ch_1", account: stripe)
    reconcile(by_bank, 30_000, "VIR", account: triodos)
    list = revenues
    by_name = list["rows"].index_by { _1["name"] }
    assert_equal [ "stripe" ], by_name["Inscription Stripe"]["accounts"].map { _1["logo"] }
    assert_equal [ "triodos" ], by_name["Virement commune"]["accounts"].map { _1["logo"] }
    assert_equal [ 0, [] ], [ by_name[without.name]["reconciliations"], by_name[without.name]["accounts"] ]
  end

  # ── Colonnes de la liste ───────────────────────────────────────────────────
  test "la colonne TVA : un taux, ou les taux distincts croissants d'une pièce multi-taux" do
    @hub.expenses.create!(name: "Facture mixte", amount_excl_vat_euros: "0", vat_rate: "21", status: "processing", payment_type: "bank_transfer",
                          invoice_date: Date.current, expense_type: "services_and_goods",
                          lines_attributes: [ { label: "Services", amount_euros: "100", vat_rate: "21" },
                                              { label: "Biens", amount_euros: "50", vat_rate: "6" },
                                              { label: "Transport", amount_euros: "10", vat_rate: "12" } ])
    by_name = expenses["rows"].index_by { _1["name"] }
    assert_equal [ "21 %", false ], [ by_name["Terreau bio 40L"]["vat_rate"], by_name["Terreau bio 40L"]["multi_rate"] ]
    assert_equal [ "6 + 12 + 21 %", true ], [ by_name["Facture mixte"]["vat_rate"], by_name["Facture mixte"]["multi_rate"] ]
  end

  test "la ventilation par projet : la case est pleine pour une pièce ventilée, vide sinon, et les projets sont nommés" do
    project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @expense.allocations.create!(project: project, amount_cents: 10_000)
    allocated = revenue("Facture design", euros: 100)
    allocated.allocations.create!(project: project, amount_cents: 10_000)
    revenue("Don")
    d = expenses["rows"].first
    assert_equal [ true, [ "Jardin Dupont" ] ], [ d["allocation"], d["project"] ]
    by_name = revenues["rows"].index_by { _1["name"] }
    assert_equal [ true, [ "Jardin Dupont" ] ], [ by_name["Facture design"]["allocation"], by_name["Facture design"]["project"] ]
    assert_equal false, by_name["Don"]["allocation"]
  end

  test "les colonnes par défaut des recettes : date, pièce, ventilation, pôle, HTVA, catégorie, libellé, client" do
    assert_equal %w[date number allocation pole amount_excl_vat category name client], revenues.dig("columns", "order").first(8)
  end

  test "le liseré : une recette porte son pôle (nom, couleur), une dépense tous ses pôles dans l'ordre des pôles" do
    academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery", position: 1, enabled: true)
    revenue("Formation", pole: academy)
    revenue("Don")
    @expense.update!(pole_ids: [ nursery.id, academy.id ])
    by_name = revenues["rows"].index_by { _1["name"] }
    assert_equal [ "Academy", "#b01a19" ], [ by_name["Formation"].dig("pole", "name"), by_name["Formation"].dig("pole", "color") ]
    assert_nil by_name["Don"]["pole"]
    assert_equal [ [ "Academy", "#b01a19" ], [ "Pépinière-école", "#ef9b0d" ] ],
                 expenses["rows"].first["poles"].map { [ _1["name"], _1["color"] ] }
  end

  # ── Filtres et onglets ─────────────────────────────────────────────────────
  test "le filtre pôle des dépenses porte sur TOUS leurs pôles et recalcule les totaux ; il se combine avec la recherche et le statut" do
    academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery", position: 1, enabled: true)
    @expense.update!(pole_ids: [ academy.id, nursery.id ])
    single = expense("Facture pépinière seule", euros: 40, pole_ids: [ nursery.id ])
    paid = expense("Autre pièce Academy", euros: 40, status: "paid", pole_ids: [ academy.id ])

    l = expenses(pole_id: academy.id)
    assert_equal [ @expense.name, paid.name ].sort, names(l).sort
    assert_not_includes names(l), single.name
    assert_equal 12_100 + 4_000, l.dig("totals", "total_incl_vat")
    assert_equal [ @expense.name, single.name ].sort, names(expenses(pole_id: nursery.id)).sort
    assert_equal [ @expense.name ], names(expenses(pole_id: academy.id, q: "Terreau", status: "processing"))
  end

  test "les onglets comptent dans la recherche en cours, et un onglet vide le dit sans effacer les filtres" do
    expense("Terreau A", status: "ready_for_payment")
    expense("Terreau B", status: "paid")
    expense("Outils", status: "ready_for_payment")
    l = expenses(q: "Terreau")
    assert_equal [ 3, 1, 1, 0, 1 ], l["tabs"].map { _1["number"] }, "Terreau A, Terreau B et le terreau bio du setup"
    empty = expenses(q: "Terreau", status: "planned")
    assert_empty empty["rows"]
    assert empty.dig("filters", "active")
    assert_not empty["none"], "le hub a des dépenses : c'est le filtre qui vide la liste"
  end

  test "les onglets des recettes : « À encaisser » vient en premier et compte dans les filtres" do
    academy = @hub.poles.create!(label: "Academy", canonical_key: "academy", position: 0, enabled: true)
    nursery = @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery", position: 1, enabled: true)
    revenue("Formation A", status: "confirmed", pole: academy)
    revenue("Formation B", status: "received", pole: academy)
    revenue("Plants", status: "confirmed", pole: nursery)
    l = revenues(pole_id: academy.id)
    assert_equal [ nil, "confirmed" ], l["tabs"].first(2).map { _1["key"] }
    assert_equal [ 2, 1 ], l["tabs"].first(2).map { _1["number"] }
    assert_empty revenues(status: "draft")["rows"]
  end

  test "le filtre montant : bornes TTC comprises, virgule décimale, bornes inversées remises dans l'ordre, borne illisible sans effet" do
    revenue("Petite", euros: 50)
    revenue("Moyenne", euros: 100)
    revenue("Grande", euros: 500.5)
    assert_equal %w[Grande Moyenne], names(revenues(amount_min: "100", amount_max: "500,50")).sort
    l = revenues(amount_min: "500,50", amount_max: "100")
    assert_equal %w[Grande Moyenne], names(l).sort
    assert_equal [ 10_000, 50_050 ], [ l.dig("filters", "min_amount"), l.dig("filters", "max_amount") ]
    assert_equal [ "Grande" ], names(revenues(amount_min: "200"))
    unreadable = revenues(amount_min: "abc")
    assert_equal 3, unreadable["total"]
    assert_nil unreadable.dig("filters", "min_amount")
    assert_not unreadable.dig("filters", "active"), "une borne illisible n'est pas un filtre"
  end

  test "« Sans justificatif » ne garde que les pièces sans document, et compte dans les autres filtres seulement" do
    with = expense("Avec pièce")
    with.documents.attach(io: StringIO.new("%PDF-1.4"), filename: "f.pdf", content_type: "application/pdf")
    expense("Sans pièce")
    l = expenses(receipt: "missing")
    assert_includes names(l), "Sans pièce"
    assert_not_includes names(l), "Avec pièce"
    assert_equal "missing", l.dig("filters", "receipt")
    assert l.dig("filters", "active")
    assert_equal l["total"], l.dig("filters", "without_receipt")
    assert_equal expenses["filters"]["without_receipt"], expenses(status: "paid")["filters"]["without_receipt"], "le nombre ne bouge pas avec l'onglet"
  end

  test "le filtre projet ventilé ne propose que les projets déjà ventilés, et ne garde que leurs pièces" do
    garden = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    Project.create!(hub: @hub, name: "Verger école", kind: "design", creator: @user)
    on_garden = revenue("Sur le jardin")
    on_garden.allocations.create!(project: garden, amount_cents: 1_000)
    revenue("Sans projet")
    assert_equal [ "Sur le jardin" ], names(revenues(project_id: garden.id))
    assert revenues.dig("filters", "options", "allocated_projects")
    get "/api/v1/my/administration/projects", params: { allocated: "recettes" }
    assert_equal [ "Jardin Dupont" ], JSON.parse(response.body)["groups"].flat_map { |g| g["options"].map { _1["label"] } }
  end

  test "la recherche trouve une recette par son numéro de pièce, en entier ou en partie, et par le nom complet du client" do
    r = revenue("Inscription Focus")
    other = revenue("Autre")
    assert_equal [ "Inscription Focus" ], names(revenues(q: r.piece_reference))
    assert_equal [ "Inscription Focus" ], names(revenues(q: r.piece_reference.downcase.delete_prefix("r-")))
    assert_empty names(revenues(q: other.piece_reference.sub("R-", "D-")))
    r.update!(contact: @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Dubois"))
    l = revenues(q: "léa dubois")
    assert_equal [ "Inscription Focus" ], names(l)
    assert_equal "Léa DUBOIS", l["rows"].first.dig("client", "name")
  end

  test "la recherche des dépenses trouve un numéro de pièce" do
    ex = expense("Achat", euros: 80)
    expense("Autre", euros: 30)
    assert ex.piece_reference.start_with?("D-")
    assert_equal [ "Achat" ], names(expenses(q: ex.piece_reference))
  end

  test "la liste montre tout le filtre sans pagination, ses totaux et son nombre de pièces" do
    105.times { |i| expense("Dépense #{i}") }
    expense("Payée", euros: 7, status: "paid")
    l = expenses
    assert_equal 107, l["total"], "106 + la dépense du setup"
    assert_not l["truncated"]
    assert_equal 107, l["rows"].size
    assert_equal 1_057_00 + 12_100, l.dig("totals", "total_incl_vat")
    assert_equal 1_050_00 + 12_100, expenses(status: "processing").dig("totals", "total_incl_vat")
  end

  # ── Exercice ───────────────────────────────────────────────────────────────
  test "sans choix, l'exercice en cours borne la liste ; « tous » lève la borne ; le choix tient d'un écran à l'autre" do
    year = Date.current.year
    expense("Facture de cette année", date: Date.new(year, 2, 1))
    expense("Facture de l'an passé", date: Date.new(year - 1, 11, 1))
    assert_not_includes names(expenses), "Facture de l'an passé"
    assert_includes names(expenses), "Facture de cette année"
    assert_equal [ "Facture de l'an passé" ], names(expenses(fiscal_year: year - 1))
    assert_includes names(expenses(fiscal_year: "all")), "Facture de l'an passé"
    # Le choix fait sur les recettes est celui des dépenses (même session, retenu par l'API).
    revenues(fiscal_year: year - 1)
    assert_equal year - 1, expenses.dig("context", "fiscal_year")
    assert_equal [ "Facture de l'an passé" ], names(expenses)
  end

  test "le filtre trimestre ne propose que les trimestres de l'exercice" do
    year = Date.current.year
    expense("Ancienne", date: Date.new(year - 1, 5, 1))
    keys = expenses(fiscal_year: year - 1).dig("filters", "options", "quarters").map { _1["key"] }
    assert_includes keys, "#{year - 1}-T2"
    assert_not_includes keys, "#{year}-T1"
  end

  test "un exercice clôturé se signale dans le contexte" do
    year = Date.current.year
    structure = Structure.default_for(@hub)
    FiscalYear.ensure_for(structure, through: Date.new(year, 12, 31))
    past = structure.fiscal_years.find_by(starts_on: Date.new(year - 1, 1, 1)) ||
            FiscalYear.create!(hub: @hub, structure: structure, starts_on: Date.new(year - 1, 1, 1), ends_on: Date.new(year - 1, 12, 31))
    past.update_columns(status: "closed")
    fiscal_years = expenses(fiscal_year: year - 1).dig("context", "fiscal_years")
    assert_equal true, fiscal_years.find { _1["year"] == year - 1 }["closing"]
    assert_equal false, fiscal_years.find { _1["year"] == year }["closing"]
  end

  test "chaque rangée dit son exercice clôturé et les champs qui y restent libres (v1 : cellule verrouillée)" do
    year = Date.current.year
    structure = Structure.default_for(@hub)
    FiscalYear.ensure_for(structure, through: Date.new(year, 12, 31))
    former = expense("Facture 2025", date: Date.new(year - 1, 5, 1))
    former_revenue = @hub.revenues.create!(name: "Vente 2025", amount_excl_vat_euros: "10", vat_rate: "0", status: "confirmed",
                                              payment_method: "bank_transfer", date: Date.new(year - 1, 5, 1))
    past = structure.fiscal_years.find_by(starts_on: Date.new(year - 1, 1, 1)) ||
            FiscalYear.create!(hub: @hub, structure: structure, starts_on: Date.new(year - 1, 1, 1), ends_on: Date.new(year - 1, 12, 31))
    past.update_columns(status: "closed")

    assert_nil expenses(fiscal_year: year)["rows"].find { _1["id"] == @expense.id }["closing"]
    closing = expenses(fiscal_year: year - 1)["rows"].find { _1["id"] == former.id }["closing"]
    assert_equal past.label, closing["fiscal_year"]
    assert_equal Expense::FISCAL_FREE_ATTRIBUTES, closing["free"]
    assert_includes closing["free"], "status"
    assert_not_includes closing["free"], "amount_excl_vat"

    open = revenue("Vente ouverte")
    assert_nil revenues(fiscal_year: year)["rows"].find { _1["id"] == open.id }["closing"]
    row = revenues(fiscal_year: year - 1)["rows"].find { _1["id"] == former_revenue.id }
    assert_equal [ past.label, Revenue::FISCAL_FREE_ATTRIBUTES ], row["closing"].values_at("fiscal_year", "free")
    assert former.reload.fiscal_locked?
  end

  test "une structure sans dépense, un hub sans dépense : le contexte le dit" do
    other = structures(:yggdrasil)
    l = expenses(structure_id: other.id)
    assert_empty l["rows"]
    assert_equal other.id, l.dig("context", "structure", "id")
    assert_not l["none"]
    @hub.expenses.delete_all
    assert expenses["none"]
  end

  # ── La fiche ───────────────────────────────────────────────────────────────
  test "la fiche d'une dépense : mouvements, soldée ou partiellement, état vide, numéro de pièce, verrou" do
    get "#{EXPENSES}/#{@expense.id}"
    f = JSON.parse(response.body)["expense"]
    assert_empty f["transactions"]
    assert_equal [ false, [] ], [ f["settled"], f["accounts"] ]

    reconcile(@expense, -5_000, "ACOMPTE 1")
    reconcile(@expense, -3_000, "ACOMPTE 2")
    get "#{EXPENSES}/#{@expense.id}"
    f = JSON.parse(response.body)["expense"]
    assert_equal [ "ACOMPTE 1", "ACOMPTE 2" ], f["transactions"].map { _1["label"] }
    assert_equal [ -5_000, -3_000 ], f["transactions"].map { _1["amount_cents"] }
    assert_not f["settled"], "80 € sur 121 € : partiellement rapprochée"
    assert_equal "rapprochee", f.dig("deletion", "refusal")

    reconcile(@expense, -4_100, "SOLDE")
    get "#{EXPENSES}/#{@expense.id}"
    assert JSON.parse(response.body).dig("expense", "settled")
  end

  test "la fiche d'une dépense numérotée porte son numéro, son journal et ses conditions de suppression" do
    ex = expense("Facture numérotée", euros: 100, status: "paid")
    ex.update!(name: "Facture numérotée corrigée")
    get "#{EXPENSES}/#{ex.id}"
    f = JSON.parse(response.body)["expense"]
    assert f["number"].start_with?("D-")
    assert f["journal"].any?, "chaque geste sur la pièce est au journal"
    assert_equal true, f.dig("deletion", "reason_required")
    assert_equal true, f.dig("deletion", "possible")

    draft = expense("Planifiée", status: "planned")
    get "#{EXPENSES}/#{draft.id}"
    assert_equal false, JSON.parse(response.body).dig("expense", "deletion", "reason_required")
  end

  test "la fiche : le justificatif est servi avec son type, pour la visionneuse (PDF, image, autre)" do
    @expense.documents.attach(io: StringIO.new("%PDF-1.4"), filename: "facture.pdf", content_type: "application/pdf")
    @expense.documents.attach(io: StringIO.new("x"), filename: "notes.txt", content_type: "text/plain")
    get "#{EXPENSES}/#{@expense.id}"
    records = JSON.parse(response.body).dig("expense", "receipts")
    assert_equal [ [ "facture.pdf", "application/pdf" ], [ "notes.txt", "text/plain" ] ], records.map { [ _1["name"], _1["type"] ] }
    assert records.all? { _1["url"].start_with?("/rails/active_storage/blobs/") }
  end

  test "la fiche d'une recette : ses mouvements, sa ventilation, son lien de duplication" do
    r = revenue("Formation", euros: 100)
    reconcile(r, 10_000, "VIR FORMATION")
    project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    r.allocations.create!(project: project, amount_cents: 10_000)
    get "#{REVENUES}/#{r.id}"
    f = JSON.parse(response.body)["revenue"]
    assert_equal [ "VIR FORMATION" ], f["transactions"].map { _1["label"] }
    assert f["settled"]
    assert_equal [ "Jardin Dupont" ], f["allocation"].map { _1["project"] }
    assert_nil f.dig("links", "duplicate_invoice"), "une recette sans facture se duplique dans le tiroir"
  end

  test "le tiroir rouvre une pièce par son id, jamais celle d'un autre hub" do
    elsewhere = hubs(:catalunya).expenses.create!(name: "Ailleurs", amount_excl_vat_euros: "1", vat_rate: "0", status: "paid", payment_type: "bank_transfer")
    get "#{EXPENSES}/#{@expense.id}"
    assert_response :success
    get "#{EXPENSES}/#{elsewhere.id}"
    assert_response :not_found
  end
  # ── Justificatif, fournisseur, TVA, numéro ─────────────────────────────────
  test "le justificatif d'une recette : manquant, interne (avec son titre), attendu pour un brouillon ; un document le rend présent" do
    revenue("Facture client")
    revenue("Inscription Focus", origine_interne: "inscription")
    revenue("Devis", status: "draft")
    by_name = revenues["rows"].index_by { _1["name"] }
    assert_equal "manquant", by_name["Facture client"].dig("record", "state")
    assert_equal [ "interne", "Pièce interne : paiement d'inscription" ], [ by_name["Inscription Focus"].dig("record", "state"), by_name["Inscription Focus"].dig("record", "title") ]
    assert_equal "attendu", by_name["Devis"].dig("record", "state")
    assert_equal 1, revenues["filters"]["without_receipt"], "seule la facture client est à justifier : l'interne et le brouillon n'attendent rien"

    @expense.documents.attach(io: StringIO.new("%PDF"), filename: "facture.pdf", content_type: "application/pdf")
    @expense.documents.attach(io: StringIO.new("%PDF"), filename: "preuve.pdf", content_type: "application/pdf")
    record = expenses["rows"].find { _1["id"] == @expense.id }["record"]
    assert_equal [ "present", 2 ], [ record["state"], record["number"] ]
  end

  test "le fournisseur d'une dépense et le client d'une recette mènent à la fiche du contact, ou à la recherche par nom" do
    notion = @hub.contacts.create!(kind: "organisation", organisation_name: "Notion")
    expense("Facture", supplier: "Google")
    expense("Abonnement", supplier_contact: notion)
    revenue("Vente", contact: notion)
    by_name = expenses["rows"].index_by { _1["name"] }
    assert_equal "/app/administration/suppliers?name=Google", by_name["Facture"].dig("supplier", "url")
    assert_equal "/app/administration/suppliers?contact=#{notion.id}", by_name["Abonnement"].dig("supplier", "url")
    assert_equal "/app/administration/suppliers?contact=#{notion.id}", revenues["rows"].first.dig("client", "url")
  end

  test "la TVA non déductible se lit dans la colonne TVA" do
    expense("Quincaillerie", euros: 24.2, vat_rate: "non_deductible")
    assert_equal "TVA non déductible", expenses["rows"].find { _1["name"] == "Quincaillerie" }["vat_rate"]
  end

  test "le numéro de pièce est dans la liste et dans la fiche" do
    ex = expense("Facture numérotée", euros: 100, status: "paid")
    assert_equal ex.piece_reference, expenses["rows"].find { _1["id"] == ex.id }["number"]
    get "#{EXPENSES}/#{ex.id}"
    assert_equal ex.piece_reference, JSON.parse(response.body).dig("expense", "number")
  end

  test "la liste ne fait pas de requête par ligne pour l'état de rapprochement" do
    reconcile(@expense, -12_100, "VIREMENT")
    queries = lambda do |&block|
      account = 0
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, charge|
        account += 1 unless charge[:name].to_s.in?([ "SCHEMA", "TRANSACTION" ]) || charge[:cached]
      end
      block.call
      ActiveSupport::Notifications.unsubscribe(subscriber)
      account
    end
    base = queries.call { expenses }
    8.times do |i|
      ex = expense("Pièce #{i}", euros: 10)
      reconcile(ex, -1_000, "VIREMENT #{i}")
    end
    grandi = queries.call { expenses }
    assert_operator grandi, :<=, base + 2, "8 pièces rapprochées de plus ne doivent pas ajouter de requête par ligne (#{base} → #{grandi})"
  end
end
