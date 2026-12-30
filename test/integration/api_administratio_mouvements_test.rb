require "test_helper"

# A5 — Administratif › Mouvements en API, jumeau du tableau v1
# (`Administratio::TransactionsController#index`, `_rangee`, `champ`, le
# panneau) : onglets et compteurs, exercice, totaux, de quoi dessiner chaque
# ligne sans appel par ligne, l'édition d'une cellule et le gel d'un mouvement
# venu de la banque ou né d'une pièce payée en espèces.
class ApiAdministratioMouvementsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    grant!(@user, :administratio, hub: @hub)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "mouvements", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @structure = Structure.default_for(@hub)
    @caisse = CashAccount.caisse_for(@hub, structure: @structure)
    @banque = @hub.cash_accounts.create!(name: "Compte courant", kind: "bank", structure: @structure)
  end

  def mouvement(euros, direction, date: Date.new(2026, 3, 10), compte: @caisse, **attrs)
    compte.transactions.create!(date: date, amount_euros: euros, direction: direction, counterpart: "Exemple", **attrs)
  end

  def body = response.parsed_body
  def lignes = body["transactions"].index_by { _1["id"] }
  def code = body.dig("error", "code")
  def depense(nom = "Plants pour la forêt comestible")
    @hub.expenses.create!(name: nom, supplier: "Pépinière Exemple", amount_excl_vat_euros: "5", vat_rate: "exempt",
                          status: "planned", payment_type: "bank_transfer", invoice_date: Date.new(2026, 3, 10), structure: @structure)
  end

  def cloturer_2025
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
        .update_column(:status, "closed")
  end

  def cellule(tx, field, value)
    patch "/api/v1/administratio/transactions/#{tx.id}/field", params: { field: field, value: value }, headers: @auth, as: :json
  end

  test "sans jeton : 401 ; sans le scope administratio : 403" do
    get "/api/v1/administratio/transactions"
    assert_response :unauthorized
    autre = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    get "/api/v1/administratio/transactions", headers: { "Authorization" => "Bearer #{autre.raw_token}" }
    assert_response :forbidden
  end

  test "les onglets du tableau v1 : compteurs sur le filtre, l'onglet choisi, les totaux au cent" do
    rapproche = mouvement("5", "out", compte: @banque, bank_ref: "EXTRAIT-1")
    rapproche.reconcile_with!(depense)
    mouvement("100,10", "in", compte: @banque, bank_ref: "EXTRAIT-2")
    mouvement("0,20", "out", status: "ignored")
    mouvement("7", "out", source: "cash_expense")
    mouvement("1", "in", date: Date.new(2025, 12, 31))
    mouvement("9", "in", compte: CashAccount.caisse_for(@other_hub))

    get "/api/v1/administratio/transactions", params: { year: 2026, all: true }, headers: @auth
    assert_response :success
    assert_equal 4, body["count_all"], "l'année 2026, rien d'un autre hub"
    assert_equal({ "to_reconcile" => 1, "reconciled" => 1, "ignored" => 1, "cash" => 1 }, body["counts_by_tab"])
    assert_equal({ "count" => 4, "credit_cents" => 10_010, "debit_cents" => 1_220 }, body["totals"])
    assert_equal [ 4, false ], [ body["transactions"].size, body["capped"] ]

    get "/api/v1/administratio/transactions", params: { year: 2026, tab: "reconciled" }, headers: @auth
    assert_equal "reconciled", body["tab"]
    assert_equal [ rapproche.id ], body["transactions"].pluck("id")
    assert_equal({ "count" => 1, "credit_cents" => 0, "debit_cents" => 500 }, body["totals"])
    assert_equal 4, body["count_all"], "les compteurs restent ceux du filtre, avant l'onglet"
  end

  test "une ligne se dessine sans appel par ligne : compte, source, sens, pièce et son lien, gel, cellules" do
    nom = "Achat de plants pour la forêt comestible du verger nord"
    rapproche = mouvement("5", "out", compte: @banque, bank_ref: "EXTRAIT-1", category: "Plants")
    rapproche.reconcile_with!(depense(nom))
    piece = mouvement("7", "out", source: "cash_expense")
    libre = mouvement("3", "in", memo: "Vente au marché")

    get "/api/v1/administratio/transactions", params: { all: true }, headers: @auth
    banque = lignes[rapproche.id]
    assert_equal({ "id" => @banque.id, "name" => "Compte courant", "kind" => "bank" }, banque["cash_account"])
    assert_equal [ "bank", "out", "bank", "Plants" ], banque.values_at("source_kind", "direction", "frozen", "category")
    assert_equal({ "type" => "Expense", "id" => rapproche.reconciled_document_id, "name" => nom,
                   "url" => "/app/administration/expenses?record=#{rapproche.reconciled_document_id}" },
                 banque["reconciled_document"])
    assert_equal %w[counterpart memo category], banque["edit_fields"]
    assert_equal false, banque["deletable"]

    assert_equal [ "cash", "cash_piece", false ], lignes[piece.id].values_at("source_kind", "frozen", "deletable")
    assert_equal %w[counterpart memo category], lignes[piece.id]["edit_fields"]

    ouvert = lignes[libre.id]
    assert_equal [ "manual", nil, "in", true, false ], ouvert.values_at("source_kind", "frozen", "direction", "deletable", "fiscal_locked")
    assert_equal %w[date cash_account_id counterpart memo category credit debit], ouvert["edit_fields"]
    assert_nil ouvert["reconciled_document"]
  end

  test "pas de requête par ligne : le nombre de requêtes ne grandit pas avec les lignes" do
    compter = lambda do
      n = 0
      abonne = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, p| n += 1 unless p[:name] == "SCHEMA" || p[:cached] }
      get "/api/v1/administratio/transactions", params: { all: true }, headers: @auth
      ActiveSupport::Notifications.unsubscribe(abonne)
      n
    end
    2.times { |i| mouvement("1", "out", compte: @banque, bank_ref: "A#{i}").reconcile_with!(depense("Pièce #{i}")) }
    avant = compter.call
    6.times { |i| mouvement("1", "out", compte: @banque, bank_ref: "B#{i}").reconcile_with!(depense("Autre #{i}")) }
    assert_equal avant, compter.call
  end

  test "un exercice clôturé : ligne verrouillée, seule la note bouge, ni suppression ni cellule figée" do
    ancien = mouvement("3", "in", date: Date.new(2025, 6, 1))
    cloturer_2025

    get "/api/v1/administratio/transactions/#{ancien.id}", headers: @auth
    ligne = body["transaction"]
    assert_equal [ true, false, %w[memo] ], ligne.values_at("fiscal_locked", "deletable", "edit_fields")

    cellule(ancien, "counterpart", "Autre")
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code
    delete "/api/v1/administratio/transactions/#{ancien.id}", params: { reason: "Doublon" }, headers: @auth
    assert_equal "fiscal_year_closed", code
    cellule(ancien, "memo", "Note après clôture")
    assert_response :success
    assert_equal "Note après clôture", ancien.reload.memo
  end

  test "le gel, comme le panneau v1 : un mouvement de la banque garde date, sens, montant et compte (422 movement_frozen)" do
    banque = mouvement("12", "out", compte: @banque, bank_ref: "EXTRAIT-9")
    [ { date: "2026-04-01" }, { amount_euros: "13" }, { direction: "in" }, { cash_account_id: @caisse.id } ].each do |changement|
      patch "/api/v1/administratio/transactions/#{banque.id}", params: changement, headers: @auth, as: :json
      assert_response :unprocessable_content, changement.inspect
      assert_equal [ "movement_frozen", "bank" ], [ code, body.dig("error", "reason") ]
      assert body.dig("error", "fields").any?
    end
    assert_equal [ Date.new(2026, 3, 10), -1_200, @banque.id ], banque.reload.values_at(:date, :amount_cents, :cash_account_id)

    patch "/api/v1/administratio/transactions/#{banque.id}", params: { counterpart: "Fournisseur Exemple", memo: "Facture 12",
                                                                        date: "2026-03-10", amount_euros: "12", direction: "out" },
                                                             headers: @auth, as: :json
    assert_response :success, "les champs libres se corrigent ; renvoyer les valeurs figées inchangées passe"
    assert_equal "Fournisseur Exemple", banque.reload.counterpart

    piece = mouvement("7", "out", source: "cash_expense")
    patch "/api/v1/administratio/transactions/#{piece.id}", params: { amount_euros: "8" }, headers: @auth, as: :json
    assert_equal [ "movement_frozen", "cash_piece", [ "amount" ] ], [ code, body.dig("error", "reason"), body.dig("error", "fields") ]
  end

  test "un mouvement manuel change de compte dans le hub ; un compte d'ailleurs est un 404" do
    libre = mouvement("4", "out")
    patch "/api/v1/administratio/transactions/#{libre.id}", params: { cash_account_id: @banque.id, amount_euros: "5" }, headers: @auth, as: :json
    assert_response :success
    assert_equal [ @banque.id, -500 ], libre.reload.values_at(:cash_account_id, :amount_cents)
    assert_equal "out", response.parsed_body.dig("transaction", "amount_cents").negative? ? "out" : "in",
                 "un montant seul garde le sens : une sortie reste une sortie"

    ailleurs = CashAccount.caisse_for(@other_hub)
    patch "/api/v1/administratio/transactions/#{libre.id}", params: { cash_account_id: ailleurs.id }, headers: @auth, as: :json
    assert_response :not_found
    assert_equal @banque.id, libre.reload.cash_account_id
  end

  test "une cellule : liste blanche, montant et sens, date, compte, et le gel" do
    libre = mouvement("4", "out")
    cellule(libre, "credit", "12,50 €")
    assert_response :success
    assert_equal [ 1_250, "in" ], body["transaction"].values_at("amount_cents", "direction")
    cellule(libre, "debit", "abc")
    assert_equal [ "invalid", "debit" ], [ code, body.dig("error", "field") ]
    cellule(libre, "date", "2026-05-02")
    assert_equal "2026-05-02", body.dig("transaction", "date")
    cellule(libre, "date", "02/05/2026")
    assert_equal "invalid", code
    cellule(libre, "cash_account_id", @banque.id)
    assert_equal @banque.id, body.dig("transaction", "cash_account", "id")
    cellule(libre, "category", "  Ventes  ")
    assert_equal "Ventes", libre.reload.category
    cellule(libre, "status", "ignored")
    assert_equal "field_not_editable", code
    assert_equal "unmatched", libre.reload.status

    banque = mouvement("3", "out", compte: @banque, bank_ref: "EXTRAIT-3")
    %w[date cash_account_id credit debit].each do |figee|
      cellule(banque, figee, figee == "date" ? "2026-01-01" : "1")
      assert_equal [ "movement_frozen", [ figee ] ], [ code, body.dig("error", "fields") ], figee
    end
    cellule(banque, "memo", "Frais bancaires")
    assert_response :success
  end

  # Règles de la page Mouvements v1 (redirigée vers l'écran React) : pas de
  # pagination, totaux en pied, recherche, compte, rien d'un autre hub.
  test "sans pagination : tous les mouvements, entrées et sorties totalisées sur tout le filtre" do
    55.times { |i| mouvement("2", "out", counterpart: "Sortie #{i}") }
    mouvement("100", "in", counterpart: "Don")
    get "/api/v1/administratio/transactions", params: { all: true }, headers: @auth
    assert_response :success
    assert_equal 56, body["transactions"].size
    assert_equal({ "count" => 56, "credit_cents" => 10_000, "debit_cents" => 11_000 }, body["totals"])
  end

  test "la recherche : contrepartie, note ou catégorie sans casse, avec le filtre de compte, jamais un autre hub" do
    a = mouvement("5", "out", counterpart: "Brico Namur")
    b = mouvement("6", "out", counterpart: "Autre", memo: "chez BRICO")
    c = mouvement("7", "out", counterpart: "Divers", category: "Matériel brico")
    d = mouvement("8", "out", counterpart: "Brico Banque", compte: @banque)
    mouvement("9", "out", counterpart: "Brico Ailleurs", compte: CashAccount.caisse_for(@other_hub))
    mouvement("4", "out", counterpart: "Sans rapport")

    get "/api/v1/administratio/transactions", params: { q: "brico", all: true }, headers: @auth
    assert_equal [ a.id, b.id, c.id, d.id ].sort, body["transactions"].pluck("id").sort
    get "/api/v1/administratio/transactions", params: { q: "brico", cash_account_id: @banque.id, all: true }, headers: @auth
    assert_equal [ d.id ], body["transactions"].pluck("id")
  end

  test "le plafond de all=true se dit (capped)" do
    3.times { mouvement("1", "in") }
    Api::V1::Administratio::TransactionsController.plafond = 2
    get "/api/v1/administratio/transactions", params: { all: true }, headers: @auth
    assert_equal [ 2, true, 2 ], [ body["cap"], body["capped"], body["transactions"].size ]
    assert_equal 3, body.dig("totals", "count")
  ensure
    Api::V1::Administratio::TransactionsController.plafond = Api::V1::Administratio::TransactionsController::CAP
  end

  test "la pagination d'avant tient : limit et offset, sans cap" do
    3.times { |i| mouvement("1", "in", date: Date.new(2026, 1, 1 + i)) }
    get "/api/v1/administratio/transactions", params: { limit: 2, offset: 2 }, headers: @auth
    assert_equal 1, body["transactions"].size
    assert_nil body["cap"]
  end

  test "l'OpenAPI décrit la liste, la cellule et le gel" do
    get "/api/v1/openapi.json"
    paths = response.parsed_body["paths"]
    assert_match(/counts_by_tab/, paths.dig("/administratio/transactions", "get", "summary"))
    assert_match(/movement_frozen/, paths.dig("/administratio/transactions/{id}", "patch", "summary"))
    assert_match(/field_not_editable/, paths.dig("/administratio/transactions/{id}/field", "patch", "summary"))
  end

  test "la liste porte les comptes du hub : filtre, cellule de compte et saisie" do
    CashAccount.caisse_for(@other_hub)
    get "/api/v1/administratio/transactions", headers: @auth
    attendus = @hub.cash_accounts.ordered.map { |a| { "id" => a.id, "name" => a.name, "kind" => a.kind } }
    assert_equal attendus, body["accounts"]
    assert_includes body["accounts"], { "id" => @banque.id, "name" => "Compte courant", "kind" => "bank" }
    assert body["accounts"].none? { _1["id"] == CashAccount.caisse_for(@other_hub).id }, "rien d'un autre hub"
  end

  test "un mouvement rapproché garde date, montant et compte : on défait le rapprochement d'abord" do
    tx = mouvement("5", "out")
    tx.reconcile_with!(depense)

    get "/api/v1/administratio/transactions/#{tx.id}", headers: @auth
    assert_equal [ "reconciled", %w[counterpart memo category] ], body["transaction"].values_at("frozen", "edit_fields")

    [ { amount_euros: "6" }, { date: "2026-04-01" }, { direction: "in" }, { cash_account_id: @banque.id } ].each do |changement|
      patch "/api/v1/administratio/transactions/#{tx.id}", params: changement, headers: @auth, as: :json
      assert_equal [ "movement_frozen", "reconciled" ], [ code, body.dig("error", "reason") ], changement.inspect
    end
    %w[date cash_account_id credit debit].each do |figee|
      cellule(tx, figee, figee == "date" ? "2026-01-01" : "1")
      assert_equal [ "movement_frozen", [ figee ] ], [ code, body.dig("error", "fields") ], figee
    end
    assert_equal [ -500, Date.new(2026, 3, 10), @caisse.id ], tx.reload.values_at(:amount_cents, :date, :cash_account_id)
    cellule(tx, "memo", "Plants du verger")
    assert_response :success

    delete "/api/v1/administratio/transactions/#{tx.id}/reconcile", headers: @auth
    cellule(tx, "debit", "6")
    assert_response :success
    assert_equal -600, tx.reload.amount_cents
  end

  test "un amount_cents négatif sans direction dit lui-même la sortie" do
    libre = mouvement("4", "in")
    patch "/api/v1/administratio/transactions/#{libre.id}", params: { amount_cents: -300 }, headers: @auth, as: :json
    assert_response :success
    assert_equal -300, libre.reload.amount_cents
    patch "/api/v1/administratio/transactions/#{libre.id}", params: { amount_cents: 700 }, headers: @auth, as: :json
    assert_equal -700, libre.reload.amount_cents, "un montant positif garde le sens existant"
  end
end
