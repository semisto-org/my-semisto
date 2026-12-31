require "test_helper"

# A6 : Administratif › Rapprochement en API, jumeau de l'écran v1
# (`Administratio::ReconciliationController`, #1580) : la file notée en une
# passe, les vues écartés et rapprochés, la recherche d'une autre pièce, et les
# gestes avec leurs refus nommés et le verrou d'exercice.
class ApiAdministratioReconciliationTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
    grant!(@user, :administratio, hub: @hub)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "rapprochement", scopes: %w[administratio])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @structure = Structure.default_for(@hub)
    @bank = @hub.cash_accounts.create!(name: "Compte courant", kind: "bank", structure: @structure)
  end

  def transaction(euros, direction, date: Date.new(2026, 3, 10), counterpart: "Pépinière Exemple", account: @bank, **attrs)
    account.transactions.create!(date: date, amount_euros: euros, direction: direction, counterpart: counterpart, **attrs)
  end

  def expense(name, euros, date: Date.new(2026, 3, 8), supplier: "Pépinière Exemple", hub: @hub)
    hub.expenses.create!(name: name, supplier: supplier, amount_excl_vat_euros: euros, vat_rate: "exempt",
                         status: "planned", payment_type: "bank_transfer", invoice_date: date,
                         structure: hub == @hub ? @structure : Structure.default_for(hub))
  end

  def body = response.parsed_body
  def code = body.dig("error", "code")
  def file = body["movements"].index_by { _1["id"] }
  def gesture(tx, path, verb = :post, **params)
    send(verb, "/api/v1/administratio/transactions/#{tx.id}/#{path}", params: params, headers: @auth, as: :json)
  end

  def close_2025
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
        .update_column(:status, "closed")
  end

  test "sans jeton : 401 ; sans le scope administratio : 403" do
    get "/api/v1/administratio/reconciliation"
    assert_response :unauthorized
    other = ApiToken.create!(user: @user, hub: @hub, name: "p", scopes: %w[projecto])
    get "/api/v1/administratio/reconciliation", headers: { "Authorization" => "Bearer #{other.raw_token}" }
    assert_response :forbidden
  end

  test "la file : compteurs, mois, les évidents d'abord, chaque mouvement avec ses propositions et son indice" do
    record = expense("Plants pour la forêt comestible", "42")
    obvious = transaction("42", "out", date: Date.new(2026, 3, 9))
    without_track = transaction("3,17", "out", date: Date.new(2026, 4, 2), counterpart: "Frais bancaires")
    transaction("5", "out", status: "ignored")
    reconciled = transaction("8", "in")
    reconciled.reconcile_with!(@hub.revenues.create!(name: "Vente au marché", vat_rate: "exempt", amount_excl_vat_cents: 800, status: "confirmed"))
    transaction("1", "in", account: CashAccount.cash_register_for(@other_hub))

    get "/api/v1/administratio/reconciliation", params: { year: 2026 }, headers: @auth
    assert_response :success
    assert_equal({ "to_process" => 2, "ignored" => 1, "reconciled" => 1 }, body["counts"])
    assert_equal 4_200 + 317, body["total_open_cents"]
    assert_equal %w[2026-04 2026-03], body["months"]
    assert_equal [ "to_process", 1, 2, false ], body.values_at("view", "ready_count", "total_count", "filtered")
    assert_equal [ obvious.id, without_track.id ], body["movements"].pluck("id"), "les évidents d'abord"

    row = file[obvious.id]
    assert_equal [ true, { "level" => "sur", "leads" => 1 }, "expense" ], row.values_at("ready", "hint", "create_document")
    assert_equal({ "id" => @bank.id, "name" => "Compte courant", "kind" => "bank" }, row["cash_account"])
    proposal = row["proposals"].sole
    assert_equal [ "expense", record.id, true, 0 ], proposal.values_at("kind", "id", "obvious", "amount_gap_cents")
    assert_equal "/app/administration/expenses?record=#{record.id}", proposal["url"]
    assert_equal({ "method" => "POST", "path" => "/administratio/transactions/#{obvious.id}/reconcile",
                   "params" => { "document_type" => "Expense", "document_id" => record.id } }, proposal["action"])

    assert_equal [ false, { "level" => "aucune", "leads" => 0 }, [] ], file[without_track.id].values_at("ready", "hint", "proposals")

    # Le geste de la proposition, tel quel, rapproche ; la file se vide d'autant.
    post "/api/v1#{proposal.dig('action', 'path')}", params: proposal.dig("action", "params"), headers: @auth, as: :json
    assert_response :success
    assert_equal "paid", record.reload.status
    get "/api/v1/administratio/reconciliation", params: { year: 2026 }, headers: @auth
    assert_equal({ "to_process" => 1, "ignored" => 1, "reconciled" => 2 }, body["counts"])
  end

  test "pas d'appel par ligne : le nombre de requêtes ne grandit pas avec la file" do
    count = lambda do
      n = 0
      subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") { |*, p| n += 1 unless p[:name] == "SCHEMA" || p[:cached] }
      get "/api/v1/administratio/reconciliation", headers: @auth
      ActiveSupport::Notifications.unsubscribe(subscriber)
      n
    end
    2.times { |i| expense("Pièce #{i}", (10 + i).to_s) && transaction((10 + i).to_s, "out") }
    before = count.call
    6.times { |i| expense("Autre #{i}", (20 + i).to_s) && transaction((20 + i).to_s, "out") }
    assert_equal before, count.call
    assert_equal 8, body["movements"].count { _1["proposals"].any? }
  end

  test "la réponse porte les comptes du hub, pour le filtre de compte" do
    cash_register = CashAccount.cash_register_for(@hub, structure: @structure)
    foreign = CashAccount.cash_register_for(@other_hub)
    get "/api/v1/administratio/reconciliation", headers: @auth
    assert_equal @hub.cash_accounts.ordered.map { |a| { "id" => a.id, "name" => a.name, "kind" => a.kind } }, body["accounts"]
    assert_includes body["accounts"].pluck("id"), cash_register.id
    assert_not_includes body["accounts"].pluck("id"), foreign.id
  end

  test "les filtres de l'écran : compte, sens, mois, recherche" do
    cash_register = CashAccount.cash_register_for(@hub, structure: @structure)
    entry = transaction("10", "in", counterpart: "Client Exemple", date: Date.new(2026, 2, 3))
    output = transaction("4", "out", memo: "Facture 2026-17")
    in_cash_register = transaction("2", "out", account: cash_register)

    filter = ->(**p) { get("/api/v1/administratio/reconciliation", params: p, headers: @auth) && body["movements"].pluck("id").sort }
    assert_equal [ entry.id ], filter.(direction: "in")
    assert_equal [ in_cash_register.id ], filter.(account_id: cash_register.id)
    assert_equal [ entry.id ], filter.(month: "2026-02")
    assert_equal [ output.id ], filter.(q: "2026-17")
    assert body["filtered"]
    assert_equal 3, body.dig("counts", "to_process"), "les compteurs ne suivent pas les filtres, comme l'écran"
  end

  test "les vues écartés et rapprochés : 50 par page, la pièce et son lien" do
    name = "Achat de plants pour la forêt comestible du verger nord"
    record = expense(name, "5")
    tx = transaction("5", "out")
    tx.reconcile_with!(record)
    dismissed = transaction("1", "out", status: "ignored")

    get "/api/v1/administratio/reconciliation", params: { view: "reconciled" }, headers: @auth
    assert_equal({ "type" => "Expense", "id" => record.id, "name" => name,
                   "url" => "/app/administration/expenses?record=#{record.id}" },
                 file[tx.id]["reconciled_document"])
    assert_equal [ 1, 1, 1, 50 ], body.values_at("total_count", "page", "pages", "per_page")

    get "/api/v1/administratio/reconciliation", params: { view: "ignored" }, headers: @auth
    assert_equal [ dismissed.id ], body["movements"].pluck("id")
  end

  test "chercher une autre pièce : tous montants, dans le hub seulement" do
    tx = transaction("100", "out")
    near = expense("Grillage pour la forêt comestible", "60", supplier: "Clôtures Exemple")
    expense("Grillage d'ailleurs", "100", supplier: "Clôtures Exemple", hub: @other_hub)

    get "/api/v1/administratio/reconciliation/search", params: { transaction_id: tx.id, q: "Grillage" }, headers: @auth
    assert_response :success
    result = body["results"].sole
    assert_equal [ "expense", near.id, 4_000, false ], result.values_at("kind", "id", "amount_gap_cents", "settled").then { [ _1, _2, _3.abs, _4 ] }
    assert_equal({ "document_type" => "Expense", "document_id" => near.id }, result.dig("action", "params"))

    elsewhere = transaction("1", "out", account: CashAccount.cash_register_for(@other_hub))
    get "/api/v1/administratio/reconciliation/search", params: { transaction_id: elsewhere.id, q: "Grillage" }, headers: @auth
    assert_response :not_found
  end

  test "les gestes refusent sous un code nommé ce que l'écran n'offre pas" do
    record = expense("Plants", "5")
    other = expense("Autres plants", "5")
    tx = transaction("5", "out")

    gesture(tx, "restore")
    assert_equal "movement_not_ignored", code
    gesture(tx, "reconcile", :delete)
    assert_equal "movement_not_reconciled", code
    gesture(tx, "reconcile", document_type: "Expense", document_id: expense("Ailleurs", "5", hub: @other_hub).id)
    assert_equal "document_not_found", code

    gesture(tx, "reconcile", document_type: "Expense", document_id: record.id)
    assert_response :success
    gesture(tx, "ignore")
    assert_equal "movement_reconciled", code
    gesture(tx, "reconcile", document_type: "Expense", document_id: other.id)
    assert_equal "movement_reconciled", code
    assert_equal record, tx.reload.reconciled_document

    second = transaction("5", "out")
    gesture(second, "reconcile", document_type: "Expense", document_id: record.id)
    assert_equal [ "document_already_reconciled", tx.id ], [ code, body.dig("error", "transaction_id") ]

    record_not = transaction("7", "out", source: "cash_expense")
    gesture(record_not, "ignore")
    assert_equal "cash_piece_movement", code
    gesture(record_not, "reconcile", document_type: "Expense", document_id: other.id)
    assert_equal "cash_piece_movement", code
    assert_equal "unmatched", record_not.reload.status
  end

  test "le verrou d'exercice : payer une pièce dans un exercice clôturé est refusé sous fiscal_year_closed, rien ne bouge" do
    record = expense("Plants de 2025", "9", date: Date.new(2025, 11, 20))
    tx = transaction("9", "out", date: Date.new(2025, 12, 2))
    close_2025

    get "/api/v1/administratio/reconciliation", params: { year: 2025 }, headers: @auth
    assert file[tx.id]["fiscal_locked"]

    gesture(tx, "reconcile", document_type: "Expense", document_id: record.id)
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code
    assert_nil tx.reload.reconciled_document_id
    assert_equal "planned", record.reload.status
  end

  test "l'OpenAPI décrit la file, la recherche et les codes des gestes" do
    get "/api/v1/openapi.json"
    paths = response.parsed_body["paths"]
    assert_match(/propositions/, paths.dig("/administratio/reconciliation", "get", "summary"))
    assert paths.dig("/administratio/reconciliation/search", "get")
    assert_match(/document_already_reconciled/, paths.dig("/administratio/transactions/{id}/reconcile", "post", "summary"))
    assert_match(/movement_not_ignored/, paths.dig("/administratio/transactions/{id}/restore", "post", "summary"))
  end

  def declaration(balance_cents, quarter: 1)
    @hub.vat_declarations.create!(structure: @structure, year: 2026, quarter: quarter, filed_on: Date.new(2026, 4, 15), balance_cents: balance_cents)
  end

  test "un rapprochement à contre-sens est refusé : direction_mismatch, rien ne bouge" do
    entry = transaction("5", "in")
    output = transaction("5", "out")
    record = expense("Plants", "5")
    revenue = @hub.revenues.create!(name: "Vente au marché", vat_rate: "exempt", amount_excl_vat_cents: 500, status: "confirmed")
    to_pay = declaration(500)
    to_refund = declaration(-500, quarter: 2)

    [ [ entry, "Expense", record ], [ output, "Revenue", revenue ],
      [ entry, "VatDeclaration", to_pay ], [ output, "VatDeclaration", to_refund ] ].each do |tx, type, doc|
      gesture(tx, "reconcile", document_type: type, document_id: doc.id)
      assert_response :unprocessable_content
      assert_equal "direction_mismatch", code, "#{type} sur un mouvement #{tx.direction}"
      assert_nil tx.reload.reconciled_document_id
    end
    assert_equal [ "planned", "confirmed", nil, nil ], [ record.reload.status, revenue.reload.status, to_pay.reload.paid_on, to_refund.reload.paid_on ]

    gesture(output, "reconcile", document_type: "VatDeclaration", document_id: to_pay.id)
    assert_response :success, "une TVA à payer sort"
    gesture(entry, "reconcile", document_type: "VatDeclaration", document_id: to_refund.id)
    assert_response :success, "un remboursement de TVA entre"
  end

  test "défaire le dernier rapprochement rouvre la pièce payée par ce mouvement" do
    record = expense("Plants", "5")
    tx = transaction("5", "out")
    gesture(tx, "reconcile", document_type: "Expense", document_id: record.id)
    assert_equal [ "paid", tx.date ], record.reload.values_at(:status, :payment_date)
    gesture(tx, "reconcile", :delete)
    assert_response :success
    assert_equal [ "ready_for_payment", nil ], record.reload.values_at(:status, :payment_date)

    revenue = @hub.revenues.create!(name: "Vente au marché", vat_rate: "exempt", amount_excl_vat_cents: 800, status: "confirmed")
    entry = transaction("8", "in")
    gesture(entry, "reconcile", document_type: "Revenue", document_id: revenue.id)
    assert_equal "received", revenue.reload.status
    gesture(entry, "reconcile", :delete)
    assert_equal [ "confirmed", nil ], revenue.reload.values_at(:status, :received_at)

    vat = declaration(300)
    output = transaction("3", "out")
    gesture(output, "reconcile", document_type: "VatDeclaration", document_id: vat.id)
    assert_equal output.date, vat.reload.paid_on
    gesture(output, "reconcile", :delete)
    assert_nil vat.reload.paid_on
  end

  test "la pièce reste soldée tant qu'un autre mouvement la règle, ou quand son paiement n'est pas celui du mouvement" do
    record = expense("Plants en deux fois", "10")
    first = transaction("5", "out", date: Date.new(2026, 3, 9))
    second = transaction("5", "out", date: Date.new(2026, 3, 20))
    gesture(first, "reconcile", document_type: "Expense", document_id: record.id, partial: true)
    gesture(second, "reconcile", document_type: "Expense", document_id: record.id, partial: true)
    gesture(second, "reconcile", :delete)
    assert_equal [ "paid", first.date ], record.reload.values_at(:status, :payment_date), "le premier virement la solde encore"

    already_paid = expense("Payée en main propre", "4")
    already_paid.update!(status: "paid", payment_date: Date.new(2026, 3, 1))
    tx = transaction("4", "out")
    gesture(tx, "reconcile", document_type: "Expense", document_id: already_paid.id)
    gesture(tx, "reconcile", :delete)
    assert_equal [ "paid", Date.new(2026, 3, 1) ], already_paid.reload.values_at(:status, :payment_date), "son paiement n'était pas ce mouvement"
  end

  test "défaire un rapprochement payé dans un exercice clôturé est refusé : fiscal_year_closed, rien ne bouge" do
    record = expense("Plants de 2025", "9", date: Date.new(2025, 11, 20))
    tx = transaction("9", "out", date: Date.new(2025, 12, 2))
    gesture(tx, "reconcile", document_type: "Expense", document_id: record.id)
    assert_response :success
    close_2025

    gesture(tx, "reconcile", :delete)
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code
    assert_equal record, tx.reload.reconciled_document
    assert_equal [ "paid", Date.new(2025, 12, 2) ], record.reload.values_at(:status, :payment_date)
  end

  def registration_payment(cents)
    type = @hub.training_types.create!(name: "Stage #{SecureRandom.hex(2)}", color: "#22C55E")
    act = @hub.projects.create!(name: "Stage greffe", kind: "academy", creator: @user,
                                status: "active", registration_mode: "open", training_type: type)
    list = act.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    contact = @hub.contacts.create!(kind: "person", first_name: "Odile", last_name: "Exemple", email: "odile@exemple.org")
    participant = Recording.compose!(bucket: act, creator: @user, parent: list,
                                     recordable: Participant.new(contact: contact, status: "registered", source: "form")).recordable
    participant.payments.create!(amount_cents: cents, status: "pending", kind: "full")
  end

  test "défaire un rapprochement km laisse la note payée et sa dépense soldée : seul le mouvement revient" do
    claim = @hub.mileage_claims.create!(user: users(:two), kilometers: 100, period: "04-06/2026")
    claim.update!(status: "approved", decided_by: @user)
    tx = @bank.transactions.create!(date: Date.current, amount_cents: -claim.amount_cents, counterpart: "Remboursement km",
                                      source: "manual", status: "unmatched", currency: "EUR")
    gesture(tx, "reconcile_km", claim_id: claim.id)
    assert_response :success
    expense = claim.reload.expense

    gesture(tx, "reconcile", :delete)
    assert_response :success
    assert_equal [ nil, "unmatched" ], tx.reload.values_at(:reconciled_document_id, :status)
    assert claim.reload.paid?
    assert_equal "paid", expense.reload.status
  end

  test "défaire un encaissement d'inscription laisse le paiement et sa recette encaissés : seul le mouvement revient" do
    payment = registration_payment(17_000)
    tx = @bank.transactions.create!(date: Date.current, amount_cents: 17_000, counterpart: "ODILE EXEMPLE",
                                      source: "manual", status: "unmatched", currency: "EUR")
    gesture(tx, "reconcile_registration", payment_id: payment.id)
    assert_response :success
    revenue = tx.reload.reconciled_document

    gesture(tx, "reconcile", :delete)
    assert_response :success
    assert_nil tx.reload.reconciled_document_id
    assert payment.reload.paid?
    assert_equal "received", revenue.reload.status
  end

  test "encaisser une inscription sur un mouvement sortant : direction_mismatch, rien ne bouge" do
    payment = registration_payment(5_000)
    output = @bank.transactions.create!(date: Date.current, amount_cents: -5_000, counterpart: "ODILE EXEMPLE",
                                          source: "manual", status: "unmatched", currency: "EUR")
    assert_no_difference "Revenue.count" do
      gesture(output, "reconcile_registration", payment_id: payment.id)
    end
    assert_equal "direction_mismatch", code
    assert_equal "pending", payment.reload.status
  end

  test "la recherche ne propose pas une pièce de signe contraire" do
    tx = transaction("50", "out")
    positive = expense("Grillage pour la forêt comestible", "50", supplier: "Clôtures Exemple")
    negative = expense("Grillage remboursé", "50", supplier: "Clôtures Exemple")
    negative.update_columns(total_incl_vat_cents: -5_000, amount_excl_vat_cents: -5_000)

    get "/api/v1/administratio/reconciliation/search", params: { transaction_id: tx.id, q: "Grillage" }, headers: @auth
    assert_equal [ positive.id ], body["results"].pluck("id")
  end

  # Un virement direct « <Nom> - Focus mars 2027 » : pas de Payment en attente,
  # mais l'inscription qui doit le solde est proposée, avec le lien vers sa fiche,
  # et le geste pose le paiement puis l'encaisse.
  def due_registration(hub: @hub, first_name: "Lina", name: "Delcourt")
    type = hub.training_types.create!(name: "Focus #{SecureRandom.hex(2)}", color: "#22C55E")
    act = hub.projects.create!(name: "Focus sur mon jardin-forêt 03/2027", kind: "academy", creator: @user,
                               status: "active", registration_mode: "open", training_type: type)
    list = act.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    rate = ParticipantCategory.add_to!(list, creator: @user, attributes: { label: "Tarif", price_euros: "980" }).recordable
    contact = hub.contacts.create!(kind: "person", first_name: first_name, last_name: name, email: "#{first_name.downcase}@exemple.org")
    participant = Recording.compose!(bucket: act, creator: @user, parent: list,
      recordable: Participant.new(contact: contact, status: "registered", source: "form", participant_category: rate)).recordable
    participant.payments.create!(amount_cents: 20_000, status: "paid", kind: "deposit")
    participant
  end

  test "un virement direct pour une inscription : proposée dans la file, puis encaissée" do
    lina = due_registration
    tx = transaction("780", "in", date: Date.new(2026, 11, 3), counterpart: "LINA DELCOURT", memo: "lina delcourt-Focus mars 2027")

    get "/api/v1/administratio/reconciliation", params: { year: 2026 }, headers: @auth
    assert_response :success
    proposal = file.fetch(tx.id)["proposals"].sole
    assert_equal "inscription", proposal["kind"]
    assert_equal "sur", proposal["level"]
    assert proposal["obvious"]
    assert_equal({ "participant_id" => lina.id }, proposal.dig("action", "params"))
    assert_match %r{\A/app/projects/\d+/participants/\d+/registrations/#{lina.recording.id}\z}, proposal["url"]

    assert_difference -> { Payment.count } => 1, -> { Revenue.count } => 1 do
      gesture(tx, "reconcile_registration", participant_id: lina.id)
    end
    assert_response :success
    assert tx.reload.reconciled?
    assert_equal lina.expected_cents, lina.paid_cents
  end

  test "l'inscription d'un autre hub est introuvable" do
    elsewhere = due_registration(hub: @other_hub)
    tx = transaction("780", "in", counterpart: "LINA DELCOURT")
    assert_no_difference -> { Payment.count } do
      gesture(tx, "reconcile_registration", participant_id: elsewhere.id)
    end
    assert_response :not_found
  end

  test "sharing a transfer among registrations: the list, then the gesture" do
    lina = due_registration
    tx = transaction("500", "in", counterpart: "LINA DELCOURT", memo: "Focus")
    get "/api/v1/administratio/reconciliation/registrations", params: { transaction_id: tx.id }, headers: @auth
    assert_response :success
    row = body["sessions"].first["registrations"].sole
    assert_equal [ lina.id, 78_000, true ], row.values_at("participant_id", "due_cents", "named")

    gesture(tx, "reconcile_registrations", registrations: [ { participant_id: lina.id, amount_cents: 40_000 } ])
    assert_response :unprocessable_content
    assert_match "exactement le montant", body.dig("error", "messages").join
    refute tx.reload.reconciled?

    gesture(tx, "reconcile_registrations", registrations: [ { participant_id: lina.id, amount_cents: 50_000 } ])
    assert_response :success
    assert tx.reload.reconciled?
    assert_equal 70_000, lina.reload.paid_cents
  end

  test "sharing refuses another hub's registration, an outgoing movement, and lists nothing for it" do
    elsewhere = due_registration(hub: @other_hub)
    tx = transaction("780", "in", counterpart: "LINA DELCOURT")
    get "/api/v1/administratio/reconciliation/registrations", params: { transaction_id: tx.id }, headers: @auth
    refute_includes body["sessions"].flat_map { _1["registrations"] }.pluck("participant_id"), elsewhere.id
    gesture(tx, "reconcile_registrations", registrations: [ { participant_id: elsewhere.id, amount_cents: 78_000 } ])
    assert_response :not_found

    lina = due_registration
    out = transaction("780", "out")
    get "/api/v1/administratio/reconciliation/registrations", params: { transaction_id: out.id }, headers: @auth
    assert_empty body["sessions"]
    gesture(out, "reconcile_registrations", registrations: [ { participant_id: lina.id, amount_cents: 78_000 } ])
    assert_equal "direction_mismatch", code
  end
end
