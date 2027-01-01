require "test_helper"

# Audit comptable 2026-10-20 (priorité 2) — l'exercice d'une structure, son
# bilan, sa clôture et le verrou qu'elle pose sur les pièces.
class FiscalYearTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    Current.user = @user
    @structure = Structure.default_for(@hub)
    @y2025 = @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2025, 1, 1), ends_on: Date.new(2025, 12, 31))
  end

  teardown { Current.reset }

  def expense!(**attrs)
    @hub.expenses.create!({ name: "Terreau", amount_excl_vat_euros: "100", vat_rate: "21",
                            status: "processing", invoice_date: Date.new(2025, 3, 2) }.merge(attrs))
  end

  def revenue!(**attrs)
    @hub.revenues.create!({ name: "Formation", amount_excl_vat_cents: 50_000, vat_rate: "0",
                            status: "received", date: Date.new(2025, 3, 2), received_at: Date.new(2025, 3, 2) }.merge(attrs))
  end

  def bank
    @bank ||= @hub.cash_accounts.create!(name: "Triodos", kind: "bank", structure: @structure)
  end

  test "l'année civile s'appelle par son année, et deux exercices ne se chevauchent pas" do
    assert_equal "2025", @y2025.label
    assert @y2025.calendar?
    clash = @hub.fiscal_years.build(structure: @structure, starts_on: Date.new(2025, 7, 1), ends_on: Date.new(2026, 6, 30))
    assert_not clash.valid?
    assert clash.errors.of_kind?(:starts_on, :fiscal_year_overlap)
  end

  test "ensure_for crée les exercices de la première pièce à l'année en cours" do
    other = @hub.structures.create!(name: "Yggdrasil ASBL", vat_regime: "franchise")
    expense!(structure: other, invoice_date: Date.new(2024, 5, 1))
    years = FiscalYear.ensure_for(other, through: Date.new(2026, 10, 20))
    assert_equal %w[2024 2025 2026], years.map(&:label)
    assert_equal 3, FiscalYear.ensure_for(other, through: Date.new(2026, 10, 20)).size, "idempotent"
  end

  test "le bilan : résultat hors TVA, trésorerie, dettes et créances à la clôture" do
    expense!(amount_excl_vat_euros: "100") # 121 TTC, non payée
    expense!(amount_excl_vat_euros: "50", status: "paid", payment_date: Date.new(2025, 4, 1))
    expense!(amount_excl_vat_euros: "30", status: "paid", payment_date: Date.new(2026, 1, 10)) # payée après
    revenue!
    revenue!(amount_excl_vat_cents: 20_000, status: "confirmed", received_at: nil)
    expense!(invoice_date: Date.new(2026, 2, 1)) # autre exercice
    bank.transactions.create!(date: Date.new(2024, 12, 31), amount_cents: 10_000, status: "ignored")
    bank.transactions.create!(date: Date.new(2025, 6, 1), amount_cents: 50_000, status: "ignored")
    bank.transactions.create!(date: Date.new(2025, 6, 2), amount_cents: -6_050, status: "ignored")

    report = @y2025.report
    assert_equal "htva", report.basis
    assert_equal 70_000, report.revenues_cents
    assert_equal 18_000, report.expenses_cents
    assert_equal 52_000, report.result_cents
    account = report.accounts.find { |a| a.name == "Triodos" }
    assert_equal [ 10_000, 50_000, -6_050, 53_950 ], [ account.opening_cents, account.in_cents, account.out_cents, account.closing_cents ]
    assert_equal 12_100 + 3_630, report.debts_cents, "la non payée et celle payée après la clôture"
    assert_equal 20_000, report.receivables_cents
  end

  test "les contrôles bloquants empêchent la clôture" do
    travel_to Time.zone.local(2026, 6, 15, 12) # 2026 n'est pas encore fini
    expense!(status: "planned")
    bank.transactions.create!(date: Date.new(2025, 6, 1), amount_cents: 1_000)
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31))
    report = @y2025.report
    assert_equal %i[planned_expenses unreconciled], report.blocking_checks.map(&:key)
    assert_not report.closable?
    assert_raises(ActiveRecord::RecordInvalid) { @y2025.close!(by: @user) }
    assert @y2025.reload.open?

    y2026 = FiscalYear.find_by!(structure: @structure, starts_on: Date.new(2026, 1, 1))
    assert_includes y2026.report.blocking_checks.map(&:key), :previous_open
    assert_includes y2026.report.blocking_checks.map(&:key), :not_over
  end

  test "clôturer fige le bilan, scelle le journal et verrouille les pièces de l'exercice" do
    record = expense!
    paid_later = expense!(amount_excl_vat_euros: "30")
    @y2025.close!(by: @user)

    assert @y2025.closed?
    assert_equal 13_000, @y2025.closing["expenses_cents"]
    assert @y2025.closing.dig("journal_seal", "entry_hash").present?
    event = FinanceAuditEvent.for_record(@y2025).last
    assert_equal "closed", event.action
    assert_nil FinanceAuditEvent.verify_chain(@hub)

    record.reload
    assert record.fiscal_locked?
    assert_not record.update(amount_excl_vat_euros: "90")
    assert_match "clôturé", record.errors.full_messages.to_sentence
    assert_not record.update(invoice_date: Date.new(2026, 1, 2)), "sortir la pièce de l'exercice clôturé non plus"
    record.deletion_reason = "erreur"
    assert_not record.destroy
    assert Expense.exists?(record.id)

    assert_raises(ActiveRecord::RecordInvalid) { expense!(invoice_date: Date.new(2025, 8, 1)) }

    assert paid_later.reload.update(status: "paid", payment_date: Date.new(2026, 1, 15), project_id: nil),
           "une dette de 2025 se paie en 2026"
    assert_not record.reload.update(status: "paid", payment_date: Date.new(2025, 12, 1)),
               "un paiement ne se date pas dans l'exercice clôturé"

    fresh = expense!(invoice_date: Date.new(2026, 2, 1))
    assert_not fresh.update(invoice_date: Date.new(2025, 2, 1)), "une pièce n'entre pas dans un exercice clôturé"
  end

  test "un mouvement d'un exercice clôturé se rapproche encore mais ne change plus de montant" do
    movement = bank.transactions.create!(date: Date.new(2025, 6, 1), amount_cents: 12_100, status: "ignored")
    @y2025.close!(by: @user)
    assert movement.reload.update(memo: "note après coup")
    assert_not movement.update(amount_cents: 100)
    assert_raises(ActiveRecord::RecordInvalid) { bank.transactions.create!(date: Date.new(2025, 7, 1), amount_cents: 5) }
  end

  test "rouvrir demande un motif, va au journal et rend les pièces modifiables" do
    record = expense!
    @y2025.close!(by: @user)
    assert_raises(ActiveRecord::RecordInvalid) { @y2025.reopen!(by: @user, reason: " ") }
    @y2025.reopen!(by: @user, reason: "Facture fournisseur oubliée")
    assert @y2025.reload.open?
    assert_nil @y2025.closing
    event = FinanceAuditEvent.for_record(@y2025).last
    assert_equal [ "reopened", "Facture fournisseur oubliée" ], [ event.action, event.reason ]
    assert event.snapshot["expenses_cents"].present?, "le bilan figé reste au journal"
    assert record.reload.update(amount_excl_vat_euros: "90")
  end

  test "un exercice ne se rouvre pas si le suivant est clôturé" do
    y2024 = @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2024, 1, 1), ends_on: Date.new(2024, 12, 31))
    y2024.close!(by: @user)
    @y2025.close!(by: @user)
    assert_raises(ActiveRecord::RecordInvalid) { y2024.reopen!(by: @user, reason: "test") }
    assert y2024.errors.of_kind?(:base, :reopen_following_closed)
  end

  test "a_cloturer liste les exercices terminés encore ouverts" do
    @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2026, 1, 1), ends_on: Date.new(2026, 12, 31))
    assert_equal [ @y2025 ], FiscalYear.to_close(@hub, today: Date.new(2026, 10, 20)).to_a
  end

  # ── Priorité 3 — états légaux ─────────────────────────────────────────

  test "la rubrique légale d'une recette suit sa catégorie tant qu'on ne la choisit pas" do
    assert_equal "cotisations", revenue!(category: "Cotisations membres").legal_rubric
    assert_equal "dons_legs", revenue!(category: "Dons").legal_rubric
    assert_equal "subsides", revenue!(category: "Subside APE").legal_rubric
    training = revenue!(category: "Formations")
    assert_equal "autres", training.legal_rubric
    training.update!(category: "Subvention Région")
    assert_equal "subsides", training.legal_rubric, "suit la catégorie"
    training.update!(legal_rubric: "autres")
    training.update!(category: "Dons")
    assert_equal "autres", training.reload.legal_rubric, "un choix humain ne se réécrit pas"
    assert_equal "dons_legs", revenue!(category: "Formations", legal_rubric: "dons_legs").legal_rubric
  end

  test "l'état des recettes et dépenses au modèle légal" do
    expense!(amount_excl_vat_euros: "100", expense_type: "merchandise")
    expense!(amount_excl_vat_euros: "40", expense_type: "salaries")
    expense!(amount_excl_vat_euros: "10")
    revenue!(category: "Cotisations")
    revenue!(amount_excl_vat_cents: 20_000, category: "Subsides")
    legal = @y2025.legal
    assert_equal({ "cotisations" => 50_000, "dons_legs" => 0, "subsides" => 20_000, "autres" => 0 }, legal["revenues"])
    assert_equal 10_000, legal.dig("expenses", "marchandises")
    assert_equal 4_000, legal.dig("expenses", "remunerations")
    assert_equal 15_000, legal["expenses"].values.sum
    assert_equal @y2025.report.revenues_cents, legal["revenues"].values.sum
  end

  test "l'état du patrimoine : calculé depuis les comptes, complété par l'annexe" do
    expense!(amount_excl_vat_euros: "100") # 121 TTC dû au fournisseur
    revenue!(amount_excl_vat_cents: 20_000, status: "confirmed", received_at: nil)
    bank.transactions.create!(date: Date.new(2025, 6, 1), amount_cents: 50_000, status: "ignored")
    @y2025.update_annex!("patrimoine" => { "mobilier_materiel_roulant" => "1.250,50", "stocks" => 30_000 },
                         "droits_engagements" => "Subside promis par la Région : 5 000 €")
    assets = @y2025.legal["patrimoine"]
    assert_equal 50_000, assets.dig("avoirs", "liquidites")
    assert_equal 20_000, assets.dig("avoirs", "creances")
    assert_equal 125_050, assets.dig("avoirs", "mobilier_materiel_roulant")
    assert_equal 30_000, assets.dig("avoirs", "stocks")
    assert_equal 12_100, assets.dig("dettes", "dettes_fournisseurs")
    assert_match "Région", @y2025.legal["droits_engagements"]
    assert_match "comptabilité simplifiée", @y2025.legal["regles_evaluation"], "les règles par défaut"
    assert_equal "updated", FinanceAuditEvent.for_record(@y2025).last.action
  end

  test "l'annexe se fige avec l'exercice et les états légaux avec elle" do
    revenue!(category: "Dons")
    @y2025.update_annex!("informations" => "Première année")
    @y2025.close!(by: @user)
    assert_equal 50_000, @y2025.closing.dig("legal", "revenues", "dons_legs")
    assert_raises(ActiveRecord::RecordInvalid) { @y2025.update_annex!("informations" => "autre") }
    assert @y2025.errors.of_kind?(:base, :fiscal_year_closed_annex)
    assert_equal "Première année", @y2025.legal["informations"]
  end

  test "le PDF des comptes annuels porte l'état, l'exercice précédent et l'annexe" do
    y2024 = @hub.fiscal_years.create!(structure: @structure, starts_on: Date.new(2024, 1, 1), ends_on: Date.new(2024, 12, 31))
    revenue!(category: "Cotisations")
    pdf = FiscalYearAccountsPdf.new(@y2025)
    assert_equal "comptes-annuels-#{@structure.name.parameterize}-2025.pdf", pdf.filename
    data = pdf.render
    assert data.start_with?("%PDF")
    text = HexaPDF::Document.new(io: StringIO.new(data)).pages.map do |page|
      processor = Class.new(HexaPDF::Content::Processor) do
        attr_reader :out
        def initialize = (super(); @out = +"")
        def show_text(str) = @out << decode_text(str)
        def show_text_with_positioning(arr) = @out << arr.map { |i| i.is_a?(Numeric) ? "" : decode_text(i) }.join
      end.new
      page.process_contents(processor)
      processor.out
    end.join(" ")
    assert_match "Comptes annuels 2025", text
    assert_match "Exercice 2024", text
    assert_match "500,00", text
    assert_match "PROJET", text
    assert y2024.persisted?
  end

  # ── Priorité 4 — approbation par l'AG, décharge, dépôt ───────────────

  test "le parcours légal d'un exercice : clôturer, faire approuver, déposer" do
    today = Date.new(2026, 3, 1)
    assert_equal :to_close, @y2025.approval_stage(today)
    assert_equal Date.new(2026, 6, 30), @y2025.approval_due_on
    assert_not @y2025.approval_late?(today)
    assert @y2025.approval_late?(Date.new(2026, 7, 1))

    assembly = @hub.general_assemblies.create!(structure: @structure, held_on: Date.new(2026, 6, 13))
    assert_raises(ActiveRecord::RecordInvalid) { @y2025.record_approval!("approved_by_assembly_id" => assembly.id) }
    assert @y2025.errors.of_kind?(:base, :fiscal_year_approve_open)

    @y2025.close!(by: @user)
    assert_equal :to_approve, @y2025.approval_stage(today)
    @y2025.record_approval!("approved_by_assembly_id" => assembly.id, "discharge_granted" => "1")
    assert_equal :to_file, @y2025.approval_stage(today)
    assert_equal Date.new(2026, 7, 13), @y2025.filing_due_on
    assert @y2025.discharge_granted?
    event = FinanceAuditEvent.for_record(@y2025).last
    assert_equal [ nil, assembly.id ], event.changeset["approval.assembly_id"]

    @y2025.record_approval!("filed_on" => Date.new(2026, 7, 2))
    assert_equal :filed, @y2025.approval_stage(today)

    assert_raises(ActiveRecord::RecordInvalid) { @y2025.reopen!(by: @user, reason: "erreur") }
    assert @y2025.errors.of_kind?(:base, :reopen_approved)
    assert_not assembly.destroy
    assert_match "2025", assembly.errors.full_messages.to_sentence
  end

  test "l'AG d'approbation se tient après la fin de l'exercice, le dépôt après l'AG" do
    @y2025.close!(by: @user)
    early = @hub.general_assemblies.create!(structure: @structure, held_on: Date.new(2025, 6, 1))
    assert_raises(ActiveRecord::RecordInvalid) { @y2025.record_approval!("approved_by_assembly_id" => early.id) }
    assert @y2025.errors.of_kind?(:approved_by_assembly, :fiscal_year_assembly_before_end)
    assembly = @hub.general_assemblies.create!(structure: @structure, held_on: Date.new(2026, 6, 13))
    assert_raises(ActiveRecord::RecordInvalid) do
      @y2025.reload.record_approval!("approved_by_assembly_id" => assembly.id, "filed_on" => Date.new(2026, 6, 1))
    end
    @y2025.reload.record_approval!("approved_by_assembly_id" => assembly.id, "filed_on" => Date.new(2026, 7, 1))
    @y2025.record_approval!("approved_by_assembly_id" => nil)
    assert_equal [ nil, false, nil ], [ @y2025.approved_by_assembly_id, @y2025.discharge_granted, @y2025.filed_on ]
  end
end
