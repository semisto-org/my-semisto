require "test_helper"
require "rake"

# Issue #372 — reprise de l'export CSV Notion des notes de frais kilométriques.
# La clé de reprise est (hub, `KM-n`) : un rejeu ne duplique jamais. Les lignes
# « Payée » arrivent en `paid` avec leur pièce comptable ; un demandeur inconnu du
# hub est ignoré (isolation) plutôt qu'importé au hasard.
class MileageImportNotionTest < ActiveSupport::TestCase
  CSV_PATH = Rails.root.join("test/fixtures/files/notion_mileage_claims.csv").to_s

  setup do
    @hub = hubs(:wallonie)
    Rails.application.load_tasks unless Rake::Task.task_defined?("mileage:import_notion")
  end

  def run_import
    task = Rake::Task["mileage:import_notion"]
    task.reenable
    capture_io { task.invoke(CSV_PATH, @hub.slug) }
  end

  test "importe les notes historiques en préservant les identifiants KM-n" do
    run_import

    assert_equal 2, @hub.mileage_claims.count, "la ligne au demandeur inconnu est ignorée"
    first = @hub.mileage_claims.find_by(sequence_number: 1)
    assert_equal users(:one), first.user
    assert_equal 120, first.kilometers
    assert_equal 42, first.rate_cents
    assert_equal 5_040, first.amount_cents
    assert_equal "01-03/2025", first.period
    assert_equal "paid", first.status
    assert_equal "KM-1", first.reference

    second = @hub.mileage_claims.find_by(sequence_number: 2)
    assert_equal users(:two), second.user
    assert_equal "submitted", second.status
  end

  test "une note payée reçoit sa pièce comptable au montant exact" do
    run_import

    expense = @hub.mileage_claims.find_by(sequence_number: 1).expense
    assert_not_nil expense
    assert_equal 5_040, expense.total_incl_vat_cents
    assert_equal "reimbursement", expense.payment_type
    assert_equal "paid", expense.status
    assert_nil @hub.mileage_claims.find_by(sequence_number: 2).expense, "une note non payée n'a pas de pièce"
  end

  test "l'import est idempotent : un second passage ne duplique rien" do
    run_import
    assert_no_difference [ -> { @hub.mileage_claims.count }, -> { @hub.expenses.count } ] do
      run_import
    end
  end

  test "un remboursement historique déjà rapproché ne regénère pas de pièce" do
    # 50,40 € déjà justifié à la main dans le compte bancaire.
    expense = @hub.expenses.create!(name: "Virement KM ancien", vat_rate: "exempt", amount_excl_vat_cents: 5_040,
                                   invoice_date: Date.new(2025, 4, 2), status: "paid", payment_type: "bank_transfer")
    account = CashAccount.cash_register_for(@hub)
    tx = account.transactions.create!(amount_cents: -5_040, currency: "EUR", date: Date.new(2025, 4, 2),
                                      source: "manual", status: "unmatched")
    tx.reconcile_with!(expense)

    assert_no_difference -> { @hub.expenses.count } do
      run_import
    end
    assert_nil @hub.mileage_claims.find_by(sequence_number: 1).expense
  end
end

# Reprise 2026-10-20 — l'historique complet, avec le corps des pages Notion.
class MileageNotionResumptionTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    Rails.application.load_tasks unless Rake::Task.task_defined?("mileage:restore_from_notion")
    @km37 = @hub.expenses.create!(name: "Remboursement frais km KM-37 (historique)", supplier: "", vat_rate: "exempt",
                                  amount_excl_vat_cents: 6_627, invoice_date: Date.new(2026, 9, 28), status: "paid",
                                  payment_type: "bank_transfer")
    @rows = [
      { sequence_number: 23, kilometers: "95.5", rate_cents: 42, amount_cents: 4_011, period: "27/01/2026",
        status: "paid", created_at: "2026-01-29T10:59:49Z", requester_email: "two@example.com",
        journey: "Villers-Exemple - D'ici - Villers-Exemple\n\nSource : Notion" },
      { sequence_number: 37, kilometers: "141", rate_cents: 47, amount_cents: 6_627, period: "09/2026",
        status: "paid", created_at: "2026-09-23T13:47:23Z", requester_email: "one@example.com",
        journey: "AR Namur : 141 km", expense_id: @km37.id },
      { sequence_number: 5, kilometers: "1290", rate_cents: 42, amount_cents: 54_180, period: "11/2024 à 03/2025",
        status: "approved", created_at: "2025-04-23T19:21:07Z", external_requester_name: "Salomé Moreels",
        external_requester_email: "salome@example.org", journey: "Formations" }
    ]
  end

  def run_resumption(confirm: "oui-importer", rows: @rows)
    file = Tempfile.new([ "km", ".json" ])
    file.write(rows.to_json)
    file.flush
    task = Rake::Task["mileage:restore_from_notion"]
    task.reenable
    ENV["FICHIER"] = file.path
    ENV["CONFIRM"] = confirm
    capture_io { task.invoke(@hub.slug) }
  ensure
    ENV.delete("FICHIER")
    ENV.delete("CONFIRM")
    file&.close!
  end

  test "sans CONFIRM, l'aperçu n'écrit rien" do
    assert_no_difference -> { @hub.mileage_claims.count } do
      run_resumption(confirm: nil)
    end
  end

  test "importe le détail des trajets, les km décimaux et le montant au centime" do
    run_resumption

    note = @hub.mileage_claims.find_by!(sequence_number: 23)
    assert_equal users(:two), note.user
    assert_equal BigDecimal("95.5"), note.kilometers
    assert_equal "95,5", note.kilometers_label
    assert_equal 4_011, note.amount_cents
    assert_includes note.journey, "Villers-Exemple - D'ici - Villers-Exemple"
    assert_equal "paid", note.status
    assert_equal Date.new(2026, 1, 29), note.paid_on
    assert_equal Time.zone.parse("2026-01-29T10:59:49Z"), note.created_at
  end

  test "un demandeur sans compte garde son nom, sans compte créé" do
    assert_no_difference -> { User.count } do
      run_resumption
    end
    note = @hub.mileage_claims.find_by!(sequence_number: 5)
    assert_nil note.user
    assert_equal "Salomé Moreels", note.requester_name
    assert_equal "salome@example.org", note.external_requester_email
  end

  test "relie la dépense historique nommée, sans en créer, et lui donne un fournisseur" do
    assert_no_difference -> { @hub.expenses.count } do
      run_resumption
    end
    assert_equal @km37, @hub.mileage_claims.find_by!(sequence_number: 37).expense
    assert_equal users(:one).full_name, @km37.reload.supplier
    assert_nil @hub.mileage_claims.find_by!(sequence_number: 23).expense
  end

  test "une dépense dont le montant ne colle pas fait tout échouer" do
    @km37.update!(amount_excl_vat_cents: 6_600)
    assert_raises(ArgumentError) { run_resumption }
    assert_equal 0, @hub.mileage_claims.count, "la transaction est annulée"
  end

  test "une note approuvée se paie par le rapprochement de son virement, et un rejeu ne la fait pas redescendre" do
    run_resumption
    note = @hub.mileage_claims.find_by!(sequence_number: 5)
    assert_equal "approved", note.status

    account = CashAccount.cash_register_for(@hub)
    tx = account.transactions.create!(amount_cents: -54_180, currency: "EUR", date: Date.new(2025, 4, 23),
                                      source: "manual", status: "unmatched")
    tx.reconcile_with_mileage_claim!(note)
    assert_equal "paid", note.reload.status
    assert_equal "Salomé Moreels", note.expense.supplier

    assert_no_difference [ -> { @hub.mileage_claims.count }, -> { @hub.expenses.count } ] do
      run_resumption
    end
    assert_equal "paid", note.reload.status
  end

  # Dépôt public : le fichier de reprise réel vit hors du dépôt (FICHIER=), plus de test sur son contenu.
end
