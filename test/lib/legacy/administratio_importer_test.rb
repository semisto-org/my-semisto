require "test_helper"

# Étape 8 — Legacy::AdministratioImporter + sous-importeurs Legacy::Administratio::*.
# Données legacy SYNTHÉTIQUES inline (patron academy_importer_test) : chaque `row`
# imite une ligne du snapshot prod (pré-jointe par l'extracteur). Hub cible :
# hubs(:wallonie).
class LegacyAdministratioImporterTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
  end

  def importer = Legacy::AdministratioImporter.new(hub: @hub)

  # --- Lignes legacy synthétiques ------------------------------------------

  def connection_row(overrides = {})
    { id: 1, provider: "coda_import", bank_name: "Triodos", iban: "BE26 1122 3344 5529",
      status: "linked", accounting_scope: "general", organization_id: 1, is_virtual: false }.merge(overrides)
  end

  def cash_connection_row(overrides = {})
    connection_row(id: 3, provider: "cash", bank_name: "Caisse", iban: nil, is_virtual: true).merge(overrides)
  end

  def expense_row(overrides = {})
    { id: 1, name: "Location grange", category: "Frais généraux", expense_type: "services_and_goods",
      billing_zone: "belgium", status: "paid", payment_type: "transfer_triodos",
      vat_rate: "21", amount_excl_vat: "123.45", vat_21: "25.92", vat_12: "0.0", vat_6: "0.0",
      total_incl_vat: "149.37", invoice_date: Date.new(2025, 3, 1), payment_date: Date.new(2025, 3, 10),
      paid_by: "", reimbursed: false, supplier: "Ferme du Bois", supplier_contact_id: nil,
      poles: [ "academy" ], projectable_type: nil, projectable_id: nil, notes: "",
      billable_to_client: false, rebilling_status: nil, eu_vat_amount: "0.0", allocations: [] }.merge(overrides)
  end

  def expense_note_row(overrides = {})
    { id: 1, number: "NF-2026-0001", subject: "Frais kilométriques T1 2026", note_date: Date.new(2026, 4, 14),
      status: "draft", contact_id: nil, organization_id: 1, notes: "À finaliser", total_cents: 2150,
      lines: [ { id: 1, expense_note_id: 1, position: 0, label: "Déplacements T1",
                 unit_amount_cents: 43, quantity: "50.0", line_total_cents: 2150 } ] }.merge(overrides)
  end

  def revenue_row(overrides = {})
    { id: 1, label: "Hébergements CFC", category: "Hébergement", amount: "120.00", amount_excl_vat: "99.17",
      vat_21: "20.83", vat_6: "0.0", vat_rate: "21%", vat_exemption: false, status: "received",
      payment_method: "Virement", pole: "design_studio", date: Date.new(2025, 6, 1), paid_at: Date.new(2025, 6, 15),
      contact_id: nil, projectable_type: nil, projectable_id: nil, description: "", notes: "",
      invoice_url: "", stripe_payment_intent_id: nil, contribution_semisto_amount: "0.0", revenue_type: "" }.merge(overrides)
  end

  def transaction_row(overrides = {})
    { id: 1, bank_connection_id: 1, provider_transaction_id: "tx-abc-1", date: Date.new(2025, 3, 12),
      booking_date: Date.new(2025, 3, 12), amount: "-149.37", currency: "EUR",
      counterpart_name: "Ferme du Bois", counterpart_iban: "BE00 0000 0000 0000",
      remittance_info: "Facture 2025-03", internal_reference: nil, category: nil, status: "matched" }.merge(overrides)
  end

  def reconciliation_row(overrides = {})
    { id: 1, bank_transaction_id: 1, reconcilable_type: "Expense", reconcilable_id: 1,
      confidence: "manual", matched_by_id: nil, notes: nil, amount: "149.37" }.merge(overrides)
  end

  # --- 1. Comptes (bank_connections → CashAccount) ---------------------------

  test "importe compte bancaire et caisse ; les caisses des 2 organisations fusionnent dans LA caisse du hub" do
    importer.run(cash_accounts: [
      connection_row,
      cash_connection_row,
      cash_connection_row(id: 4, organization_id: 2) # caisse de la 2e organisation legacy
    ])

    bank = LegacyRef.for("bank_connections", 1).new_record
    assert_equal [ "Triodos", "BE26 1122 3344 5529", "bank", @hub ], [ bank.name, bank.iban, bank.kind, bank.hub ]

    caisse = LegacyRef.for("bank_connections", 3).new_record
    assert_equal "cash", caisse.kind
    assert_equal caisse, LegacyRef.for("bank_connections", 4).new_record # même caisse
    assert_equal 1, @hub.cash_accounts.caisses.count
    assert_equal 2, @hub.cash_accounts.count
  end

  test "un compte bancaire créé à la main AVANT import fusionne par IBAN" do
    existing = @hub.cash_accounts.create!(name: "Compte courant", kind: "bank", iban: "BE26 1122 3344 5529")
    assert_no_difference -> { CashAccount.count } do
      importer.run(cash_accounts: [ connection_row ])
    end
    assert_equal existing, LegacyRef.for("bank_connections", 1).new_record
    assert_equal "Compte courant", existing.reload.name # le nom vivant n'est jamais écrasé
  end

  # --- 2. Dépenses : mapping fidèle, montants exacts au centime ---------------

  test "importe une dépense : montants au centime, TVA recalculée identique au legacy" do
    imp = importer
    imp.run(expenses: [ expense_row ])

    expense = LegacyRef.for("expenses", 1).new_record
    assert_equal 12_345, expense.amount_excl_vat_cents
    assert_equal 2_592, expense.vat_cents          # 12345 × 21 % = 2592.45 → 2592
    assert_equal 14_937, expense.total_incl_vat_cents # = TTC legacy 149.37 au centime
    assert_equal [ "Location grange", "Frais généraux", "services_and_goods", "paid", "bank_transfer", "21", "belgium" ],
                 [ expense.name, expense.category, expense.expense_type, expense.status, expense.payment_type,
                   expense.vat_rate, expense.billing_zone ]
    assert_equal [ Date.new(2025, 3, 1), Date.new(2025, 3, 10), "Ferme du Bois", @hub ],
                 [ expense.invoice_date, expense.payment_date, expense.supplier, expense.hub ]
    assert_equal 0, imp.expense_importer.total_mismatches
  end

  test "mapping payment_type et expense_type legacy → clés cibles" do
    importer.run(expenses: [
      expense_row(id: 1, payment_type: "card_triodos"),
      expense_row(id: 2, payment_type: "member"),
      expense_row(id: 3, payment_type: nil),
      expense_row(id: 4, expense_type: "corporate_tax", payment_type: "stripe_fee")
    ])
    assert_equal "bank_card",     LegacyRef.for("expenses", 1).new_record.payment_type
    assert_equal "reimbursement", LegacyRef.for("expenses", 2).new_record.payment_type
    assert_equal "other",         LegacyRef.for("expenses", 3).new_record.payment_type
    assert_equal [ "taxes", "other" ], LegacyRef.for("expenses", 4).new_record.then { [ _1.expense_type, _1.payment_type ] }
  end

  test "taux « na »/vide : retrouvé depuis la TVA comptabilisée, sinon exempt" do
    imp = importer
    imp.run(expenses: [
      expense_row(id: 1, vat_rate: "na", vat_21: "0.0", total_incl_vat: "123.45"),
      expense_row(id: 2, vat_rate: nil, vat_21: "25.92", total_incl_vat: "149.37"),
      expense_row(id: 3, vat_rate: nil, vat_21: "0.0", vat_6: "7.41", total_incl_vat: "130.86")
    ])
    assert_equal "exempt", LegacyRef.for("expenses", 1).new_record.vat_rate
    assert_equal "21",     LegacyRef.for("expenses", 2).new_record.vat_rate
    assert_equal "6",      LegacyRef.for("expenses", 3).new_record.vat_rate
    assert_equal 12_345,   LegacyRef.for("expenses", 1).new_record.total_incl_vat_cents # exempt → TTC = HT
    assert_equal 0, imp.expense_importer.total_mismatches
  end

  test "écart TTC legacy (multi-taux) vs recalcul mono-taux : compté, jamais silencieux" do
    # 21 % ET 6 % mélangés côté legacy (TTC 141.37) — la cible replie sur 21 %
    # (TTC recalculé 149.37) : l'écart est compté, jamais silencieux.
    imp = importer
    imp.run(expenses: [ expense_row(vat_rate: "21", vat_21: "12.00", vat_6: "5.92", total_incl_vat: "141.37") ])
    assert_equal 1, imp.expense_importer.total_mismatches
  end

  test "timestamps legacy posés à la création" do
    t = Time.utc(2021, 3, 4, 10, 30)
    importer.run(expenses: [ expense_row(created_at: t, updated_at: t) ])
    expense = LegacyRef.for("expenses", 1).new_record
    assert_equal t, expense.created_at
    assert_equal t, expense.updated_at
  end

  test "pôle, contact fournisseur et projet résolus (Pole canonique + LegacyRef)" do
    pole = @hub.poles.create!(label: "Academy", canonical_key: "academy")
    contact = @hub.contacts.create!(kind: "organisation", organisation_name: "Ferme du Bois")
    LegacyRef.link!("contacts", 77, contact)
    project = Project.create!(hub: @hub, creator: @creator, name: "Formation jardin-forêt", kind: "academy")
    LegacyRef.link!("academy_trainings", 40, project)

    importer.run(expenses: [ expense_row(supplier_contact_id: 77, projectable_type: "Academy::Training", projectable_id: 40) ])

    expense = LegacyRef.for("expenses", 1).new_record
    assert_equal pole, expense.pole
    assert_equal contact, expense.supplier_contact
    assert_equal project, expense.project
  end

  test "pôle legacy inconnu de POLE_KEYS : compté non-mappé, dépense créée sans pôle" do
    imp = importer
    report = imp.run(expenses: [ expense_row(poles: [ "cantine" ]) ])
    assert_nil LegacyRef.for("expenses", 1).new_record.pole
    assert_equal 1, imp.expense_importer.poles_unmapped
    assert_equal 0, report[:expenses][:unresolved] # pas un domaine legacy : pas d'unresolved ref
  end

  # Le test historique disait « lab » sans équivalent — PÉRIMÉ depuis
  # l'arbitrage Michael 2026-07-06 (« lab » → design_lab, 1 dépense au
  # snapshot). Il ne passait que parce que le hub des fixtures n'a aucun pôle,
  # et rougissait dès qu'un pôle canonique résiduel traînait en base (#503).
  test "« lab » est mappé design_lab (arbitrage 2026-07-06) quand le pôle canonique existe" do
    @hub.ensure_default_poles!
    importer.run(expenses: [ expense_row(poles: [ "lab" ]) ])
    assert_equal "design_lab", LegacyRef.for("expenses", 1).new_record.pole.canonical_key
  end

  test "clé mappée mais pôle canonique absent du hub : compté non-mappé, dépense sans pôle" do
    imp = importer
    imp.run(expenses: [ expense_row(poles: [ "lab" ]) ])
    assert_nil LegacyRef.for("expenses", 1).new_record.pole
    assert_equal 1, imp.expense_importer.poles_unmapped
  end

  test "ventilation vers pole_projects (pas encore importé) → unresolved loggée, puis healing au rejeu" do
    row = expense_row(allocations: [ { id: 9, expense_id: 1, projectable_type: "PoleProject", projectable_id: 31,
                                       amount: "149.37", notes: "" } ])
    importer.run(expenses: [ row ])

    expense = LegacyRef.for("expenses", 1).new_record
    assert_nil expense.project # créée SANS le lien (FK optionnelle), jamais bloquée
    assert LegacyUnresolvedRef.exists?(from_table: "expenses", target_table: "pole_projects", target_legacy_id: "31")

    # Le domaine pole_projects arrive, on rejoue → enrich répare le champ resté vide.
    project = Project.create!(hub: @hub, creator: @creator, name: "Pépinière 2025", kind: "circle")
    LegacyRef.link!("pole_projects", 31, project)
    importer.run(expenses: [ row ])
    assert_equal project, expense.reload.project
  end

  test "ventilation MULTI-projets : projet vide, détail intégral préservé en notes, compté" do
    row = expense_row(allocations: [
      { id: 1, expense_id: 1, projectable_type: "Academy::Training", projectable_id: 40, amount: "100.00", notes: "part formation" },
      { id: 2, expense_id: 1, projectable_type: "Design::Project", projectable_id: 12, amount: "49.37", notes: "" }
    ])
    imp = importer
    report = imp.run(expenses: [ row ])

    expense = LegacyRef.for("expenses", 1).new_record
    assert_nil expense.project
    assert_equal 1, imp.expense_importer.multi_allocations
    notes = expense.notes.to_plain_text
    assert_includes notes, "Ventilation legacy sur 2 projets"
    assert_includes notes, "Academy::Training #40 : 100.00 € — part formation"
    assert_includes notes, "Design::Project #12 : 49.37 €"
    assert_equal 0, report[:expenses][:unresolved] # aucun lien tenté : rien de non-résolu
  end

  test "refacturation / remboursement / TVA UE repliés en notes (aucun champ cible)" do
    importer.run(expenses: [ expense_row(billable_to_client: true, rebilling_status: "to_invoice",
                                         reimbursement_date: Date.new(2025, 4, 2),
                                         eu_vat_amount: "12.34", eu_vat_rate: "21", notes: "Note vivante") ])
    notes = LegacyRef.for("expenses", 1).new_record.notes.to_plain_text
    assert_includes notes, "Note vivante"
    assert_includes notes, "Refacturable client (legacy)"
    assert_includes notes, "Refacturation client (legacy) : à facturer"
    assert_includes notes, "Remboursé le 2025-04-02"
    assert_includes notes, "TVA UE autoliquidée (legacy) : 12.34 € (taux 21)"
  end

  # --- 3. Notes de frais → Expense (remboursement) ---------------------------

  test "note de frais → Expense remboursement, total exact au centime, lignes en notes" do
    contact = @hub.contacts.create!(kind: "person", first_name: "Eric", last_name: "Duval")
    LegacyRef.link!("contacts", 147, contact)
    importer.run(expense_notes: [ expense_note_row(contact_id: 147) ])

    expense = LegacyRef.for("expense_notes", 1).new_record
    assert_equal [ "Frais kilométriques T1 2026", "reimbursement", "planned", "exempt", contact ],
                 [ expense.name, expense.payment_type, expense.status, expense.vat_rate, expense.supplier_contact ]
    assert_equal 2_150, expense.amount_excl_vat_cents
    assert_equal 2_150, expense.total_incl_vat_cents # exempt → TTC = total legacy exact
    assert_equal Date.new(2026, 4, 14), expense.invoice_date
    nf_notes = expense.notes.to_plain_text
    assert_includes nf_notes, "Note de frais legacy NF-2026-0001"
    assert_includes nf_notes, "Déplacements T1 : 0.43 € × 50.0 = 21.50 €"
    assert_includes nf_notes, "À finaliser"
  end

  # --- 4. Recettes ------------------------------------------------------------

  test "importe une recette : montants au centime, TVA « 21% » → 21, pole design_studio → design_lab" do
    pole = @hub.poles.create!(label: "Design Lab", canonical_key: "design_lab")
    imp = importer
    imp.run(revenues: [ revenue_row ])

    revenue = LegacyRef.for("revenues", 1).new_record
    assert_equal 9_917, revenue.amount_excl_vat_cents
    assert_equal 2_083, revenue.vat_cents           # 9917 × 21 % = 2082.57 → 2083 = vat_21 legacy
    assert_equal 12_000, revenue.total_incl_vat_cents
    assert_equal [ "Hébergements CFC", "Hébergement", "received", "bank_transfer", "21", pole, @hub ],
                 [ revenue.name, revenue.category, revenue.status, revenue.payment_method, revenue.vat_rate,
                   revenue.pole, revenue.hub ]
    assert_equal Date.new(2025, 6, 1), revenue.date
    assert_equal Date.new(2025, 6, 15), revenue.received_at
    assert_equal 0, imp.revenue_importer.total_mismatches
  end

  test "IDs externes M4 préservés en notes : Stripe payment intent, facture, contribution" do
    importer.run(revenues: [ revenue_row(stripe_payment_intent_id: "pi_3XYZ", invoice_url: "https://x.test/f.pdf",
                                         contribution_semisto_amount: "15.00", revenue_type: "academy_registration",
                                         description: "Acompte formation") ])
    notes = LegacyRef.for("revenues", 1).new_record.notes.to_plain_text
    assert_includes notes, "Stripe payment intent : pi_3XYZ"
    assert_includes notes, "Facture (legacy) : https://x.test/f.pdf"
    assert_includes notes, "Contribution Semisto (legacy) : 15.00 €"
    assert_includes notes, "Type legacy : academy_registration"
    assert_includes notes, "Acompte formation"
  end

  test "recette « Caisse » → cash : le modèle cible CRÉDITE la caisse du TTC" do
    importer.run(revenues: [ revenue_row(payment_method: "Caisse") ])
    revenue = LegacyRef.for("revenues", 1).new_record
    assert_equal "cash", revenue.payment_method
    movement = revenue.cash_transaction
    assert_equal [ 12_000, "cash_revenue", "matched" ], [ movement.amount_cents, movement.source, movement.status ]
    assert_equal @hub.cash_accounts.caisses.first, movement.cash_account
  end

  test "recette d'une inscription Academy : remonte au projet-bucket du participant" do
    Legacy::AcademyImporter.new(hub: @hub, creator: @creator).run(
      trainings: [ { id: 40, title: "Formation jardin-forêt" } ],
      registrations: [ { id: 7, training_id: 40, contact_name: "Léa Martin", contact_email: "lea@example.org" } ]
    )
    importer.run(revenues: [ revenue_row(projectable_type: "Academy::TrainingRegistration", projectable_id: 7) ])
    assert_equal LegacyRef.for("academy_trainings", 40).new_record,
                 LegacyRef.for("revenues", 1).new_record.project
  end

  # --- 5. Mouvements bancaires (bank_transactions → Transaction) ---------------

  test "importe un mouvement : cents signés exacts, sens dérivé du signe, statut verbatim" do
    t = Time.utc(2025, 3, 12, 8, 0)
    importer.run(
      cash_accounts: [ connection_row ],
      transactions: [ transaction_row(created_at: t, updated_at: t),
                      transaction_row(id: 2, amount: "1263.00", status: "unmatched", counterpart_name: "Stripe") ]
    )

    debit = LegacyRef.for("bank_transactions", 1).new_record
    assert_equal(-14_937, debit.amount_cents)
    assert_equal [ "out", "matched", "manual", "Ferme du Bois", "Facture 2025-03", Date.new(2025, 3, 12) ],
                 [ debit.direction, debit.status, debit.source, debit.counterpart, debit.memo, debit.date ]
    assert_equal LegacyRef.for("bank_connections", 1).new_record, debit.cash_account
    assert_equal t, debit.created_at # fidélité temporelle

    credit = LegacyRef.for("bank_transactions", 2).new_record
    assert_equal 126_300, credit.amount_cents
    assert_equal "in", credit.direction
  end

  test "mouvement dont le compte manque → différé (loggé) puis réparé au rejeu (healing)" do
    imp = importer
    assert_no_difference -> { Transaction.count } do
      imp.run(transactions: [ transaction_row ]) # connexion absente
    end
    assert LegacyUnresolvedRef.exists?(from_table: "bank_transactions", target_table: "bank_connections")
    assert_nil LegacyRef.for("bank_transactions", 1) # aucun LegacyRef posé → rejouable

    importer.run(cash_accounts: [ connection_row ], transactions: [ transaction_row ])
    assert_equal LegacyRef.for("bank_connections", 1).new_record,
                 LegacyRef.for("bank_transactions", 1).new_record.cash_account
  end

  # --- 6. Rapprochement (bank_reconciliations → lien Transaction↔pièce) --------

  def run_reconciliation_chain(reconciliations:, expenses: [ expense_row ])
    importer.tap do |imp|
      imp.run(cash_accounts: [ connection_row ], expenses: expenses,
              transactions: [ transaction_row ], reconciliations: reconciliations)
    end
  end

  test "pose le lien mouvement ↔ dépense (status matched), rejeu = no-op" do
    imp = run_reconciliation_chain(reconciliations: [ reconciliation_row ])
    movement = LegacyRef.for("bank_transactions", 1).new_record
    expense = LegacyRef.for("expenses", 1).new_record
    assert_equal expense, movement.reconciled_document
    assert_equal "matched", movement.status
    assert_equal 1, imp.reconciliation_importer.links_set

    imp2 = run_reconciliation_chain(reconciliations: [ reconciliation_row ]) # rejeu
    assert_equal 0, imp2.reconciliation_importer.links_set
    assert_equal expense, movement.reload.reconciled_document
  end

  test "pièce pas encore importée → différé (loggé, aucun LegacyRef) puis healing au rejeu" do
    imp = importer
    imp.run(cash_accounts: [ connection_row ], transactions: [ transaction_row ],
            reconciliations: [ reconciliation_row(reconcilable_type: "Revenue", reconcilable_id: 9) ])
    assert_nil LegacyRef.for("bank_reconciliations", 1)
    assert LegacyUnresolvedRef.exists?(from_table: "bank_reconciliations", target_table: "revenues", target_legacy_id: "9")

    importer.run(revenues: [ revenue_row(id: 9) ],
                 reconciliations: [ reconciliation_row(reconcilable_type: "Revenue", reconcilable_id: 9) ])
    movement = LegacyRef.for("bank_transactions", 1).new_record
    assert_equal LegacyRef.for("revenues", 9).new_record, movement.reconciled_document
  end

  test "ventilation multi-pièces (1 mouvement ↔ N pièces) : skippée + journalisée, aucun lien posé" do
    imp = run_reconciliation_chain(
      expenses: [ expense_row(id: 1), expense_row(id: 2, name: "Acompte") ],
      reconciliations: [ reconciliation_row(id: 1, reconcilable_id: 1, amount: "100.00"),
                         reconciliation_row(id: 2, reconcilable_id: 2, amount: "49.37") ]
    )
    report = imp.reconciliation_importer.report
    assert_equal 2, report.skipped
    assert report.errors.all? { |e| e[:error].include?("multi-pièces") }
    assert_nil LegacyRef.for("bank_transactions", 1).new_record.reconciled_document
    assert_equal 0, imp.reconciliation_importer.links_set
  end

  # --- 7. Idempotence : rejeu × 2 = zéro doublon, zéro enrich spurious ---------

  def full_args
    @hub.poles.find_or_create_by!(canonical_key: "academy") { |p| p.label = "Academy" }
    @hub.poles.find_or_create_by!(canonical_key: "design_lab") { |p| p.label = "Design Lab" }
    {
      cash_accounts: [ connection_row, cash_connection_row ],
      expenses: [ expense_row ],
      expense_notes: [ expense_note_row ],
      revenues: [ revenue_row ],
      transactions: [ transaction_row ],
      reconciliations: [ reconciliation_row ],
      billing_config: [ { id: 1, hourly_rate: "60.0", asbl_support_rate: "0.15" } ]
    }
  end

  test "rejeu × 2 = zéro doublon ni enrich spurious sur toute la chaîne" do
    importer.run(**full_args)

    assert_no_difference [ -> { CashAccount.count }, -> { Expense.count }, -> { Revenue.count },
                           -> { Transaction.count }, -> { LegacyRef.count }, -> { LegacyUnresolvedRef.count } ] do
      summary = importer.run(**full_args)
      reports = summary.slice(:cash_accounts, :expenses, :expense_notes, :revenues, :transactions, :reconciliations).values
      assert_equal 0, reports.sum { |r| r[:created] }
      assert_equal 0, reports.sum { |r| r[:enriched] }
    end

    # Montants inchangés au centime après rejeu.
    assert_equal 14_937, LegacyRef.for("expenses", 1).new_record.total_incl_vat_cents
    assert_equal(-14_937, LegacyRef.for("bank_transactions", 1).new_record.amount_cents)
  end

  # --- 8. billing_config → hubs.settings ---------------------------------------

  test "billing_config → hubs.settings, idempotent (jamais réécrit)" do
    summary = importer.run(billing_config: [ { id: 1, hourly_rate: "60.0", asbl_support_rate: "0.15" } ])
    assert_equal "posé", summary[:billing_config]
    assert_equal({ "hourly_rate" => "60.0", "asbl_support_rate" => "0.15" }, @hub.reload.settings["legacy_billing"])

    summary = importer.run(billing_config: [ { id: 1, hourly_rate: "99.0", asbl_support_rate: "0.5" } ])
    assert_equal "déjà posé", summary[:billing_config]
    assert_equal "60.0", @hub.reload.settings["legacy_billing"]["hourly_rate"] # la valeur posée fait foi
  end

  # --- 9. Extraction (M5 cascade + pré-jointures) -------------------------------

  # Fausse connexion legacy : émule le filtrage soft-delete + les sous-requêtes
  # de cascade des SQL de l'extracteur (aucune vraie base requise).
  class FakeConnection
    Result = Struct.new(:rows) { def to_a = rows }

    def initialize(tables) = @tables = tables

    def select_all(sql)
      table = sql[/FROM (\w+)/, 1]
      rows = @tables.fetch(table, [])
      rows = rows.reject { |r| r["deleted_at"] } if sql.include?("#{table}.deleted_at IS NULL") || sql.include?("WHERE deleted_at IS NULL")
      rows = rows.select { |r| live_ids("expenses").include?(r["expense_id"]) }      if table == "expense_project_allocations"
      rows = rows.select { |r| live_ids("expense_notes").include?(r["expense_note_id"]) } if table == "expense_note_lines"
      if table == "bank_reconciliations"
        rows = rows.reject do |r|
          source = r["reconcilable_type"] == "Expense" ? "expenses" : "revenues"
          @tables.fetch(source, []).any? { |d| d["id"] == r["reconcilable_id"] && d["deleted_at"] }
        end
      end
      Result.new(rows)
    end

    def select_value(sql) = @tables.fetch(sql[/FROM (\w+)/, 1], []).size

    private

    def live_ids(table) = @tables.fetch(table, []).reject { |r| r["deleted_at"] }.map { |r| r["id"] }
  end

  def fake_connection
    FakeConnection.new(
      "bank_connections" => [ connection_row.stringify_keys ],
      "expenses" => [ expense_row.except(:allocations).stringify_keys,
                      expense_row(id: 2, name: "Supprimée").except(:allocations).merge(deleted_at: Time.utc(2025, 1, 1)).stringify_keys ],
      "expense_project_allocations" => [
        { "id" => 1, "expense_id" => 1, "projectable_type" => "PoleProject", "projectable_id" => 31, "amount" => "149.37", "notes" => "" },
        { "id" => 2, "expense_id" => 2, "projectable_type" => "PoleProject", "projectable_id" => 31, "amount" => "10.00", "notes" => "" }
      ],
      "expense_notes" => [ expense_note_row.except(:lines).stringify_keys ],
      "expense_note_lines" => [ expense_note_row[:lines].first.stringify_keys ],
      "revenues" => [ revenue_row.stringify_keys,
                      revenue_row(id: 2, label: "Supprimée").merge(deleted_at: Time.utc(2025, 1, 1)).stringify_keys ],
      "bank_transactions" => [ transaction_row.stringify_keys ],
      "bank_reconciliations" => [ reconciliation_row.stringify_keys,
                                  reconciliation_row(id: 2, bank_transaction_id: 8, reconcilable_type: "Revenue", reconcilable_id: 2).stringify_keys ],
      "billing_config" => [ { "id" => 1, "hourly_rate" => "60.0", "asbl_support_rate" => "0.15" } ]
    )
  end

  test "extraction : soft-delete exclu en CASCADE (compté), pré-jointures posées" do
    extractor = Legacy::AdministratioExtractor.new(connection: fake_connection)
    collections = extractor.collections

    assert_equal [ 1 ], collections[:expenses].map { |e| e[:id] }              # la supprimée est exclue
    assert_equal [ 1 ], collections[:expenses].first[:allocations].map { |a| a[:id] } # cascade ventilation
    assert_equal [ 1 ], collections[:revenues].map { |r| r[:id] }
    assert_equal [ 1 ], collections[:reconciliations].map { |r| r[:id] }       # cascade pièce supprimée
    assert_equal [ 1 ], collections[:expense_notes].first[:lines].map { |l| l[:id] }
    assert_equal({ "expenses" => 1, "expense_project_allocations" => 1, "revenues" => 1,
                   "bank_reconciliations" => 1 }, extractor.exclusions)
  end

  test "extracteur → importeur : les finances sont peuplées de bout en bout" do
    collections = Legacy::AdministratioExtractor.new(connection: fake_connection).collections
    summary = importer.run(**collections)

    assert_equal 1, summary[:cash_accounts][:created]
    assert_equal 1, summary[:expenses][:created]
    assert_equal 1, summary[:expense_notes][:created]
    assert_equal 1, summary[:revenues][:created]
    assert_equal 1, summary[:transactions][:created]
    assert_equal 1, summary[:diagnostics][:reconciliation_links_set]
    assert_equal "posé", summary[:billing_config]
    assert_equal LegacyRef.for("expenses", 1).new_record,
                 LegacyRef.for("bank_transactions", 1).new_record.reconciled_document
  end
end
