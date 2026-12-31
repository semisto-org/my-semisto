require "test_helper"
require_relative "../test_helpers/coda_test_helper"

# Audit comptable (priorité 7) — le lecteur CODA et l'import dans le grand livre :
# empreinte, chevauchement sans doublon, mouvement saisi à la main reconnu,
# versement Stripe écarté, contrôle de solde, défaire.
class CodaImportTest < ActiveSupport::TestCase
  include CodaTestHelper

  setup do
    @hub = hubs(:wallonie)
    @bank = @hub.cash_accounts.create!(name: "Triodos", kind: "bank")
    @m1 = { date: Date.new(2026, 10, 2), amount_cents: 150_00, name: "JEANNE DUPONT", account: "BE68539007547034",
            communication: "123456789012", structured: true }
    @m2 = { date: Date.new(2026, 10, 6), amount_cents: -42_50, name: "PEPINIERE DU BOIS", account: "BE71096123456769",
            communication: "Facture F-2026-118 plants de haie et tuteurs pour le chantier de Erpent, merci" }
    @m3 = { date: Date.new(2026, 10, 9), amount_cents: 980_12, name: "Stripe Technology Europe Ltd", account: "IE31STRP00000000000001",
            communication: "STRIPE PAYOUT" }
  end

  test "le lecteur lit soldes, mouvements, contrepartie et communication" do
    st = CodaStatement.parse(coda_text([ @m1, @m2 ], old_balance_cents: 1_000_00))
    assert_equal "BE26112233445529", st.iban
    assert_equal [ 1_000_00, 1_107_50 ], [ st.old_balance_cents, st.new_balance_cents ]
    assert st.balanced?
    one, two = st.movements
    assert_equal "+++123/4567/89012+++", one.memo
    assert_equal "JEANNE DUPONT", one.counterparty_name
    assert_equal "BE68539007547034", one.counterparty_account
    assert_equal(-42_50, two.amount_cents)
    assert_equal @m2[:communication], two.memo
    assert_raises(CodaStatement::Invalid) { CodaStatement.parse("pas un fichier") }
  end

  test "un numéro belge à 12 chiffres reçoit son IBAN" do
    text = coda_text([ @m1 ]).lines.map do |line|
      next line unless line.start_with?("1")
      account = "10001112233445529 EUR".ljust(42)
      "#{account}#{line[42..]}"
    end.join
    assert_equal "BE26112233445529", CodaStatement.parse(text).iban
  end

  test "un fichier déposé (octets bruts, UTF-8 ou Latin-1) se lit en UTF-8" do
    assert_equal "café", CodaImport.text_from("caf\xE9".b)
    assert_equal "café", CodaImport.text_from("café".b)
    assert_equal 1, CodaImport.plan(@bank, coda_text([ @m1 ]).b).count(:create)
  end

  test "importer, réimporter un extrait qui chevauche : aucun doublon" do
    import = CodaImport.import!(cash_account: @bank, text: coda_text([ @m1, @m2 ]), filename: "oct-1.cod")
    assert_equal 2, import.created_count
    assert_equal IBAN, @bank.reload.iban
    assert import.file.attached?
    tx = @bank.transactions.find_by(amount_cents: 150_00)
    assert_equal [ Date.new(2026, 10, 2), "JEANNE DUPONT", "+++123/4567/89012+++", import.id ], [ tx.date, tx.counterpart, tx.memo, tx.coda_import_id ]
    assert tx.bank_ref.present?

    again = CodaImport.import!(cash_account: @bank, text: coda_text([ @m1, @m2, @m3 ]), filename: "oct-2.cod")
    assert_equal [ 1, 2 ], [ again.created_count, again.skipped_count ]
    assert_equal 3, @bank.transactions.count
  end

  test "deux mouvements identiques le même jour entrent tous les deux" do
    CodaImport.import!(cash_account: @bank, text: coda_text([ @m1, @m1 ]), filename: "x.cod")
    assert_equal 2, @bank.transactions.count
    assert_equal 0, CodaImport.plan(@bank, coda_text([ @m1, @m1 ])).count(:create)
  end

  test "un mouvement saisi à la main est reconnu, pas doublé ; défaire lui rend sa liberté" do
    manual = @bank.transactions.create!(date: Date.new(2026, 10, 4), amount_cents: -42_50, counterpart: "Pépinière")
    import = CodaImport.import!(cash_account: @bank, text: coda_text([ @m1, @m2 ]), filename: "x.cod")
    assert_equal [ 1, 1 ], [ import.created_count, import.adopted_count ]
    assert manual.reload.bank_ref.present?
    assert_equal "Pépinière", manual.counterpart

    import.undo!
    assert import.undone?
    assert_nil manual.reload.bank_ref
    assert_equal [ manual.id ], @bank.transactions.ids
    event = FinanceAuditEvent.where(action: "deleted").order(:id).last
    assert_match "import CODA n° #{import.id}", event.reason
  end

  test "un versement Stripe est écarté quand le hub tient un compte Stripe" do
    @hub.cash_accounts.create!(name: "Stripe", kind: "bank")
    CodaImport.import!(cash_account: @bank, text: coda_text([ @m3 ]), filename: "x.cod")
    assert_equal "ignored", @bank.transactions.last.status
  end

  test "contrôle de solde : juste, puis écart" do
    import = CodaImport.import!(cash_account: @bank, text: coda_text([ @m1 ]), filename: "x.cod")
    assert_equal 0, import.balance_gap_cents
    later = CodaImport.import!(cash_account: @bank, text: coda_text([ @m2 ], old_balance_cents: 500_00), filename: "y.cod")
    assert_equal(-350_00, later.balance_gap_cents)
  end

  test "refus : autre compte, extrait faussé, caisse, import rapproché" do
    @bank.update!(iban: "BE68539007547034")
    error = assert_raises(CodaImport::Refused) { CodaImport.plan(@bank, coda_text([ @m1 ])) }
    assert_match "BE26112233445529", error.message
    @bank.update!(iban: "")

    broken = coda_text([ @m1 ]).sub(/^8.*$/) { |l| l.sub("0000000000150000", "0000000000999000") }
    assert_raises(CodaImport::Refused) { CodaImport.plan(@bank, broken) }
    assert_raises(CodaImport::Refused) { CodaImport.plan(CashAccount.cash_register_for(@hub), coda_text([ @m1 ])) }

    import = CodaImport.import!(cash_account: @bank, text: coda_text([ @m1 ]), filename: "x.cod")
    revenue = @hub.revenues.create!(name: "Inscription", amount_excl_vat_cents: 150_00, vat_rate: "exempt", status: "confirmed", date: Date.new(2026, 10, 2))
    import.transactions.first.reconcile_with!(revenue)
    assert_not import.undoable?
    assert_raises(CodaImport::Refused) { import.undo! }
  end
end
