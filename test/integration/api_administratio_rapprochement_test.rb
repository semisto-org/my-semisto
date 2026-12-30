require "test_helper"

# A6 : Administratif › Rapprochement en API, jumeau de l'écran v1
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
    assert_equal "/app/administration/expenses?record=#{piece.id}", proposition["url"]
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

  test "la réponse porte les comptes du hub, pour le filtre de compte" do
    caisse = CashAccount.caisse_for(@hub, structure: @structure)
    etrangere = CashAccount.caisse_for(@other_hub)
    get "/api/v1/administratio/reconciliation", headers: @auth
    assert_equal @hub.cash_accounts.ordered.map { |a| { "id" => a.id, "name" => a.name, "kind" => a.kind } }, body["accounts"]
    assert_includes body["accounts"].pluck("id"), caisse.id
    assert_not_includes body["accounts"].pluck("id"), etrangere.id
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
                   "url" => "/app/administration/expenses?record=#{piece.id}" },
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

  def declaration(solde_cents, trimestre: 1)
    @hub.vat_declarations.create!(structure: @structure, year: 2026, quarter: trimestre, filed_on: Date.new(2026, 4, 15), balance_cents: solde_cents)
  end

  test "un rapprochement à contre-sens est refusé : direction_mismatch, rien ne bouge" do
    entree = mouvement("5", "in")
    sortie = mouvement("5", "out")
    piece = depense("Plants", "5")
    recette = @hub.revenues.create!(name: "Vente au marché", vat_rate: "exempt", amount_excl_vat_cents: 500, status: "confirmed")
    a_payer = declaration(500)
    a_rembourser = declaration(-500, trimestre: 2)

    [ [ entree, "Expense", piece ], [ sortie, "Revenue", recette ],
      [ entree, "VatDeclaration", a_payer ], [ sortie, "VatDeclaration", a_rembourser ] ].each do |tx, type, doc|
      geste(tx, "reconcile", document_type: type, document_id: doc.id)
      assert_response :unprocessable_content
      assert_equal "direction_mismatch", code, "#{type} sur un mouvement #{tx.direction}"
      assert_nil tx.reload.reconciled_document_id
    end
    assert_equal [ "planned", "confirmed", nil, nil ], [ piece.reload.status, recette.reload.status, a_payer.reload.paid_on, a_rembourser.reload.paid_on ]

    geste(sortie, "reconcile", document_type: "VatDeclaration", document_id: a_payer.id)
    assert_response :success, "une TVA à payer sort"
    geste(entree, "reconcile", document_type: "VatDeclaration", document_id: a_rembourser.id)
    assert_response :success, "un remboursement de TVA entre"
  end

  test "défaire le dernier rapprochement rouvre la pièce payée par ce mouvement" do
    piece = depense("Plants", "5")
    tx = mouvement("5", "out")
    geste(tx, "reconcile", document_type: "Expense", document_id: piece.id)
    assert_equal [ "paid", tx.date ], piece.reload.values_at(:status, :payment_date)
    geste(tx, "reconcile", :delete)
    assert_response :success
    assert_equal [ "ready_for_payment", nil ], piece.reload.values_at(:status, :payment_date)

    recette = @hub.revenues.create!(name: "Vente au marché", vat_rate: "exempt", amount_excl_vat_cents: 800, status: "confirmed")
    entree = mouvement("8", "in")
    geste(entree, "reconcile", document_type: "Revenue", document_id: recette.id)
    assert_equal "received", recette.reload.status
    geste(entree, "reconcile", :delete)
    assert_equal [ "confirmed", nil ], recette.reload.values_at(:status, :received_at)

    tva = declaration(300)
    sortie = mouvement("3", "out")
    geste(sortie, "reconcile", document_type: "VatDeclaration", document_id: tva.id)
    assert_equal sortie.date, tva.reload.paid_on
    geste(sortie, "reconcile", :delete)
    assert_nil tva.reload.paid_on
  end

  test "la pièce reste soldée tant qu'un autre mouvement la règle, ou quand son paiement n'est pas celui du mouvement" do
    piece = depense("Plants en deux fois", "10")
    premier = mouvement("5", "out", date: Date.new(2026, 3, 9))
    second = mouvement("5", "out", date: Date.new(2026, 3, 20))
    geste(premier, "reconcile", document_type: "Expense", document_id: piece.id, partial: true)
    geste(second, "reconcile", document_type: "Expense", document_id: piece.id, partial: true)
    geste(second, "reconcile", :delete)
    assert_equal [ "paid", premier.date ], piece.reload.values_at(:status, :payment_date), "le premier virement la solde encore"

    deja_payee = depense("Payée en main propre", "4")
    deja_payee.update!(status: "paid", payment_date: Date.new(2026, 3, 1))
    tx = mouvement("4", "out")
    geste(tx, "reconcile", document_type: "Expense", document_id: deja_payee.id)
    geste(tx, "reconcile", :delete)
    assert_equal [ "paid", Date.new(2026, 3, 1) ], deja_payee.reload.values_at(:status, :payment_date), "son paiement n'était pas ce mouvement"
  end

  test "défaire un rapprochement payé dans un exercice clôturé est refusé : fiscal_year_closed, rien ne bouge" do
    piece = depense("Plants de 2025", "9", date: Date.new(2025, 11, 20))
    tx = mouvement("9", "out", date: Date.new(2025, 12, 2))
    geste(tx, "reconcile", document_type: "Expense", document_id: piece.id)
    assert_response :success
    cloturer_2025

    geste(tx, "reconcile", :delete)
    assert_response :unprocessable_content
    assert_equal "fiscal_year_closed", code
    assert_equal piece, tx.reload.reconciled_document
    assert_equal [ "paid", Date.new(2025, 12, 2) ], piece.reload.values_at(:status, :payment_date)
  end

  def paiement_inscription(cents)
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
    tx = @banque.transactions.create!(date: Date.current, amount_cents: -claim.amount_cents, counterpart: "Remboursement km",
                                      source: "manual", status: "unmatched", currency: "EUR")
    geste(tx, "reconcile_km", claim_id: claim.id)
    assert_response :success
    depense = claim.reload.expense

    geste(tx, "reconcile", :delete)
    assert_response :success
    assert_equal [ nil, "unmatched" ], tx.reload.values_at(:reconciled_document_id, :status)
    assert claim.reload.paid?
    assert_equal "paid", depense.reload.status
  end

  test "défaire un encaissement d'inscription laisse le paiement et sa recette encaissés : seul le mouvement revient" do
    payment = paiement_inscription(17_000)
    tx = @banque.transactions.create!(date: Date.current, amount_cents: 17_000, counterpart: "ODILE EXEMPLE",
                                      source: "manual", status: "unmatched", currency: "EUR")
    geste(tx, "reconcile_inscription", payment_id: payment.id)
    assert_response :success
    recette = tx.reload.reconciled_document

    geste(tx, "reconcile", :delete)
    assert_response :success
    assert_nil tx.reload.reconciled_document_id
    assert payment.reload.paid?
    assert_equal "received", recette.reload.status
  end

  test "encaisser une inscription sur un mouvement sortant : direction_mismatch, rien ne bouge" do
    payment = paiement_inscription(5_000)
    sortie = @banque.transactions.create!(date: Date.current, amount_cents: -5_000, counterpart: "ODILE EXEMPLE",
                                          source: "manual", status: "unmatched", currency: "EUR")
    assert_no_difference "Revenue.count" do
      geste(sortie, "reconcile_inscription", payment_id: payment.id)
    end
    assert_equal "direction_mismatch", code
    assert_equal "pending", payment.reload.status
  end

  test "la recherche ne propose pas une pièce de signe contraire" do
    tx = mouvement("50", "out")
    positive = depense("Grillage pour la forêt comestible", "50", supplier: "Clôtures Exemple")
    negative = depense("Grillage remboursé", "50", supplier: "Clôtures Exemple")
    negative.update_columns(total_incl_vat_cents: -5_000, amount_excl_vat_cents: -5_000)

    get "/api/v1/administratio/reconciliation/search", params: { transaction_id: tx.id, q: "Grillage" }, headers: @auth
    assert_equal [ positive.id ], body["results"].pluck("id")
  end

  # Un virement direct « <Nom> - Focus mars 2027 » : pas de Payment en attente,
  # mais l'inscription qui doit le solde est proposée, avec le lien vers sa fiche,
  # et le geste pose le paiement puis l'encaisse.
  def inscription_due(hub: @hub, prenom: "Lina", nom: "Delcourt")
    type = hub.training_types.create!(name: "Focus #{SecureRandom.hex(2)}", color: "#22C55E")
    act = hub.projects.create!(name: "Focus sur mon jardin-forêt 03/2027", kind: "academy", creator: @user,
                               status: "active", registration_mode: "open", training_type: type)
    liste = act.install_tool!(kind: "participant_list", name: "Participants", creator: @user).root_recording
    tarif = ParticipantCategory.add_to!(liste, creator: @user, attributes: { label: "Tarif", price_euros: "980" }).recordable
    contact = hub.contacts.create!(kind: "person", first_name: prenom, last_name: nom, email: "#{prenom.downcase}@exemple.org")
    participant = Recording.compose!(bucket: act, creator: @user, parent: liste,
      recordable: Participant.new(contact: contact, status: "registered", source: "form", participant_category: tarif)).recordable
    participant.payments.create!(amount_cents: 20_000, status: "paid", kind: "deposit")
    participant
  end

  test "un virement direct pour une inscription : proposée dans la file, puis encaissée" do
    lina = inscription_due
    tx = mouvement("780", "in", date: Date.new(2026, 11, 3), counterpart: "LINA DELCOURT", memo: "lina delcourt-Focus mars 2027")

    get "/api/v1/administratio/reconciliation", params: { year: 2026 }, headers: @auth
    assert_response :success
    proposition = file.fetch(tx.id)["propositions"].sole
    assert_equal "inscription", proposition["kind"]
    assert_equal "sur", proposition["level"]
    assert proposition["obvious"]
    assert_equal({ "participant_id" => lina.id }, proposition.dig("action", "params"))
    assert_match %r{\A/app/projects/\d+/participants/\d+/registrations/#{lina.recording.id}\z}, proposition["url"]

    assert_difference -> { Payment.count } => 1, -> { Revenue.count } => 1 do
      geste(tx, "reconcile_inscription", participant_id: lina.id)
    end
    assert_response :success
    assert tx.reload.reconciled?
    assert_equal lina.expected_cents, lina.paid_cents
  end

  test "l'inscription d'un autre hub est introuvable" do
    ailleurs = inscription_due(hub: @other_hub)
    tx = mouvement("780", "in", counterpart: "LINA DELCOURT")
    assert_no_difference -> { Payment.count } do
      geste(tx, "reconcile_inscription", participant_id: ailleurs.id)
    end
    assert_response :not_found
  end

  test "sharing a transfer among registrations: the list, then the gesture" do
    lina = inscription_due
    tx = mouvement("500", "in", counterpart: "LINA DELCOURT", memo: "Focus")
    get "/api/v1/administratio/reconciliation/registrations", params: { transaction_id: tx.id }, headers: @auth
    assert_response :success
    row = body["sessions"].first["registrations"].sole
    assert_equal [ lina.id, 78_000, true ], row.values_at("participant_id", "due_cents", "named")

    geste(tx, "reconcile_registrations", registrations: [ { participant_id: lina.id, amount_cents: 40_000 } ])
    assert_response :unprocessable_content
    assert_match "exactement le montant", body.dig("error", "messages").join
    refute tx.reload.reconciled?

    geste(tx, "reconcile_registrations", registrations: [ { participant_id: lina.id, amount_cents: 50_000 } ])
    assert_response :success
    assert tx.reload.reconciled?
    assert_equal 70_000, lina.reload.paid_cents
  end

  test "sharing refuses another hub's registration, an outgoing movement, and lists nothing for it" do
    elsewhere = inscription_due(hub: @other_hub)
    tx = mouvement("780", "in", counterpart: "LINA DELCOURT")
    get "/api/v1/administratio/reconciliation/registrations", params: { transaction_id: tx.id }, headers: @auth
    refute_includes body["sessions"].flat_map { _1["registrations"] }.pluck("participant_id"), elsewhere.id
    geste(tx, "reconcile_registrations", registrations: [ { participant_id: elsewhere.id, amount_cents: 78_000 } ])
    assert_response :not_found

    lina = inscription_due
    out = mouvement("780", "out")
    get "/api/v1/administratio/reconciliation/registrations", params: { transaction_id: out.id }, headers: @auth
    assert_empty body["sessions"]
    geste(out, "reconcile_registrations", registrations: [ { participant_id: lina.id, amount_cents: 78_000 } ])
    assert_equal "direction_mismatch", code
  end
end
