require "test_helper"

# A6 — Administratif › Rapprochement en API, jumeau de l'écran v1
# (`Administratio::ReconciliationController`, #1580) : la file notée en une
# passe, les vues écartés et rapprochés, la recherche d'une autre pièce, et les
# gestes avec leurs refus nommés et le verrou d'exercice.
class ApiAdministratioRapprochementTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    grant!(@user, :administratio, hub: @hub)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "rapprochement", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @structure = Structure.default_for(@hub)
    @banque = @hub.cash_accounts.create!(name: "Compte courant", kind: "bank", structure: @structure)
  end

  def mouvement(euros, direction, date: Date.new(2026, 3, 10), counterpart: "Pépinière Exemple", compte: @banque, **attrs)
    compte.transactions.create!(date: date, amount_euros: euros, direction: direction, counterpart: counterpart, **attrs)
  end

  def depense(nom, euros, date: Date.new(2026, 3, 8), supplier: "Pépinière Exemple", hub: @hub)
    hub.expenses.create!(name: nom, supplier: supplier, amount_excl_vat_euros: euros, vat_rate: "exempt",
                         status: "planned", payment_type: "bank_transfer", invoice_date: date,
                         structure: hub == @hub ? @structure : Structure.default_for(hub))
  end

  def body = response.parsed_body
  def code = body.dig("error", "code")
  def file = body["movements"].index_by { _1["id"] }
  def geste(tx, chemin, verbe = :post, **params)
    send(verbe, "/api/v1/administratio/transactions/#{tx.id}/#{chemin}", params: params, headers: @auth, as: :json)
  end

  def cloturer_2025
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
        .update_column(:status, "closed")
  end

  test "sans jeton : 401 ; sans le scope administratio : 403" do
    get "/api/v1/administratio/reconciliation"
    assert_response :unauthorized
    autre = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    get "/api/v1/administratio/reconciliation", headers: { "Authorization" => "Bearer #{autre.raw_token}" }
    assert_response :forbidden
  end

  test "la file : compteurs, mois, les évidents d'abord, chaque mouvement avec ses propositions et son indice" do
    piece = depense("Plants pour la forêt comestible", "42")
    evident = mouvement("42", "out", date: Date.new(2026, 3, 9))
    sans_piste = mouvement("3,17", "out", date: Date.new(2026, 4, 2), counterpart: "Frais bancaires")
    mouvement("5", "out", status: "ignored")
    rapproche = mouvement("8", "in")
    rapproche.reconcile_with!(@hub.revenues.create!(name: "Vente au marché", vat_rate: "exempt", amount_excl_vat_cents: 800, status: "confirmed"))
    mouvement("1", "in", compte: CashAccount.caisse_for(@other_hub))

    get "/api/v1/administratio/reconciliation", params: { year: 2026 }, headers: @auth
    assert_response :success
    assert_equal({ "to_process" => 2, "ignored" => 1, "reconciled" => 1 }, body["counts"])
    assert_equal 4_200 + 317, body["total_open_cents"]
    assert_equal %w[2026-04 2026-03], body["months"]
    assert_equal [ "to_process", 1, 2, false ], body.values_at("view", "ready_count", "total_count", "filtered")
    assert_equal [ evident.id, sans_piste.id ], body["movements"].pluck("id"), "les évidents d'abord"

    ligne = file[evident.id]
    assert_equal [ true, { "level" => "sur", "leads" => 1 }, "expense" ], ligne.values_at("ready", "hint", "create_document")
    assert_equal({ "id" => @banque.id, "name" => "Compte courant", "kind" => "bank" }, ligne["cash_account"])
    proposition = ligne["propositions"].sole
    assert_equal [ "expense", piece.id, true, 0 ], proposition.values_at("kind", "id", "obvious", "amount_gap_cents")
    assert_equal Rails.application.routes.url_helpers.administratio_expense_path(piece), proposition["url"]
    assert_equal({ "method" => "POST", "path" => "/administratio/transactions/#{evident.id}/reconcile",
                   "params" => { "document_type" => "Expense", "document_id" => piece.id } }, proposition["action"])

    assert_equal [ false, { "level" => "aucune", "leads" => 0 }, [] ], file[sans_piste.id].values_at("ready", "hint", "propositions")

    # Le geste de la proposition, tel quel, rapproche ; la file se vide d'autant.
    post "/api/v1#{proposition.dig('action', 'path')}", params: proposition.dig("action", "params"), headers: @auth, as: :json
    assert_response :success
    assert_equal "paid", piece.reload.status
    get "/api/v1/administratio/reconciliation", params: { year: 2026 }, headers: @auth
    assert_equal({ "to_process" => 1, "ignored" => 1, "reconciled" => 2 }, body["counts"])
  end

  test "pas d'appel par ligne : le nombre de requêtes ne grandit pas avec la file" do
    compter = lambda do
      n = 0
      abonne = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, p| n += 1 unless p[:name] == "SCHEMA" || p[:cached] }
      get "/api/v1/administratio/reconciliation", headers: @auth
      ActiveSupport::Notifications.unsubscribe(abonne)
      n
    end
    2.times { |i| depense("Pièce #{i}", (10 + i).to_s) && mouvement((10 + i).to_s, "out") }
    avant = compter.call
    6.times { |i| depense("Autre #{i}", (20 + i).to_s) && mouvement((20 + i).to_s, "out") }
    assert_equal avant, compter.call
    assert_equal 8, body["movements"].count { _1["propositions"].any? }
  end

  test "les filtres de l'écran : compte, sens, mois, recherche" do
    caisse = CashAccount.caisse_for(@hub, structure: @structure)
    entree = mouvement("10", "in", counterpart: "Client Exemple", date: Date.new(2026, 2, 3))
    sortie = mouvement("4", "out", memo: "Facture 2026-17")
    en_caisse = mouvement("2", "out", compte: caisse)

    filtre = ->(**p) { get("/api/v1/administratio/reconciliation", params: p, headers: @auth) && body["movements"].pluck("id").sort }
    assert_equal [ entree.id ], filtre.(direction: "in")
    assert_equal [ en_caisse.id ], filtre.(account_id: caisse.id)
    assert_equal [ entree.id ], filtre.(month: "2026-02")
    assert_equal [ sortie.id ], filtre.(q: "2026-17")
    assert body["filtered"]
    assert_equal 3, body.dig("counts", "to_process"), "les compteurs ne suivent pas les filtres, comme l'écran"
  end

  test "les vues écartés et rapprochés : 50 par page, la pièce et son lien" do
    nom = "Achat de plants pour la forêt comestible du verger nord"
    piece = depense(nom, "5")
    tx = mouvement("5", "out")
    tx.reconcile_with!(piece)
    ecarte = mouvement("1", "out", status: "ignored")

    get "/api/v1/administratio/reconciliation", params: { view: "reconciled" }, headers: @auth
    assert_equal({ "type" => "Expense", "id" => piece.id, "name" => nom,
                   "url" => Rails.application.routes.url_helpers.administratio_expense_path(piece) },
                 file[tx.id]["reconciled_document"])
    assert_equal [ 1, 1, 1, 50 ], body.values_at("total_count", "page", "pages", "per_page")

    get "/api/v1/administratio/reconciliation", params: { view: "ignored" }, headers: @auth
    assert_equal [ ecarte.id ], body["movements"].pluck("id")
  end

  test "chercher une autre pièce : tous montants, dans le hub seulement" do
    tx = mouvement("100", "out")
    proche = depense("Grillage pour la forêt comestible", "60", supplier: "Clôtures Exemple")
    depense("Grillage d'ailleurs", "100", supplier: "Clôtures Exemple", hub: @other_hub)

    get "/api/v1/administratio/reconciliation/search", params: { transaction_id: tx.id, q: "Grillage" }, headers: @auth
    assert_response :success
    resultat = body["results"].sole
    assert_equal [ "expense", proche.id, 4_000, false ], resultat.values_at("kind", "id", "amount_gap_cents", "settled").then { [ _1, _2, _3.abs, _4 ] }
    assert_equal({ "document_type" => "Expense", "document_id" => proche.id }, resultat.dig("action", "params"))

    ailleurs = mouvement("1", "out", compte: CashAccount.caisse_for(@other_hub))
    get "/api/v1/administratio/reconciliation/search", params: { transaction_id: ailleurs.id, q: "Grillage" }, headers: @auth
    assert_response :not_found
  end

  test "les gestes refusent sous un code nommé ce que l'écran n'offre pas" do
    piece = depense("Plants", "5")
    autre = depense("Autres plants", "5")
    tx = mouvement("5", "out")

    geste(tx, "restore")
    assert_equal "movement_not_ignored", code
    geste(tx, "reconcile", :delete)
    assert_equal "movement_not_reconciled", code
    geste(tx, "reconcile", document_type: "Expense", document_id: depense("Ailleurs", "5", hub: @other_hub).id)
    assert_equal "document_not_found", code

    geste(tx, "reconcile", document_type: "Expense", document_id: piece.id)
    assert_response :success
    geste(tx, "ignore")
    assert_equal "movement_reconciled", code
    geste(tx, "reconcile", document_type: "Expense", document_id: autre.id)
    assert_equal "movement_reconciled", code
    assert_equal piece, tx.reload.reconciled_document

    deuxieme = mouvement("5", "out")
    geste(deuxieme, "reconcile", document_type: "Expense", document_id: piece.id)
    assert_equal [ "document_already_reconciled", tx.id ], [ code, body.dig("error", "transaction_id") ]

    ne_de_piece = mouvement("7", "out", source: "cash_expense")
    geste(ne_de_piece, "ignore")
    assert_equal "cash_piece_movement", code
    geste(ne_de_piece, "reconcile", document_type: "Expense", document_id: autre.id)
    assert_equal "cash_piece_movement", code
    assert_equal "unmatched", ne_de_piece.reload.status
  end

  test "le verrou d'exercice : payer une pièce dans un exercice clôturé est refusé sous fiscal_year_closed, rien ne bouge" do
    piece = depense("Plants de 2025", "9", date: Date.new(2025, 11, 20))
    tx = mouvement("9", "out", date: Date.new(2025, 12, 2))
    cloturer_2025

    get "/api/v1/administratio/reconciliation", params: { year: 2025 }, headers: @auth
    assert file[tx.id]["fiscal_locked"]

    geste(tx, "reconcile", document_type: "Expense", document_id: piece.id)
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code
    assert_nil tx.reload.reconciled_document_id
    assert_equal "planned", piece.reload.status
  end

  test "l'OpenAPI décrit la file, la recherche et les codes des gestes" do
    get "/api/v1/openapi.json"
    paths = response.parsed_body["paths"]
    assert_match(/propositions/, paths.dig("/administratio/reconciliation", "get", "summary"))
    assert paths.dig("/administratio/reconciliation/search", "get")
    assert_match(/document_already_reconciled/, paths.dig("/administratio/transactions/{id}/reconcile", "post", "summary"))
    assert_match(/movement_not_ignored/, paths.dig("/administratio/transactions/{id}/restore", "post", "summary"))
  end
end
