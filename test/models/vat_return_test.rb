require "test_helper"

# Administratio — VatReturn : ventilation d'un trimestre dans les grilles de la
# déclaration TVA belge + contrôles de complétude. Priorité 5 (audit comptable
# 2026-10-20) : grilles d'après la notice Intervat.
class VatReturnTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @quarter = VatReturn::Quarter.of(Date.new(2026, 5, 15)) # T2 2026
    @in_q = Date.new(2026, 5, 10)

    @hub.revenues.create!(name: "Formation mai", amount_excl_vat_euros: "1000", vat_rate: "21", status: "received", date: @in_q)
    @hub.revenues.create!(name: "Vente plants", amount_excl_vat_euros: "200", vat_rate: "6", status: "received", date: @in_q)
    @hub.revenues.create!(name: "Cursus exempté", amount_excl_vat_euros: "500", vat_rate: "exempt", status: "confirmed", date: @in_q)
    @hub.revenues.create!(name: "Cotisation", amount_excl_vat_euros: "40", vat_rate: "exempt", status: "received",
                          date: @in_q, legal_rubric: "cotisations")
    @hub.revenues.create!(name: "Subside", amount_excl_vat_euros: "300", vat_rate: "0", status: "received",
                          date: @in_q, legal_rubric: "subsides")
    @hub.revenues.create!(name: "Atelier au Luxembourg", amount_excl_vat_euros: "150", vat_rate: "intracom", status: "received", date: @in_q)
    @hub.revenues.create!(name: "Brouillon", amount_excl_vat_euros: "999", vat_rate: "21", status: "draft", date: @in_q)
    @hub.revenues.create!(name: "Hors trimestre", amount_excl_vat_euros: "888", vat_rate: "21", status: "received", date: Date.new(2026, 1, 10))

    @hub.expenses.create!(name: "Terreau", amount_excl_vat_euros: "300", vat_rate: "21", status: "paid",
                          expense_type: "merchandise", invoice_date: @in_q)
    @hub.expenses.create!(name: "Comptable", amount_excl_vat_euros: "400", vat_rate: "21", status: "paid",
                          expense_type: "services_and_goods", invoice_date: @in_q)
    @hub.expenses.create!(name: "Lampe DE", amount_excl_vat_euros: "50", vat_rate: "intracom", status: "paid",
                          billing_zone: "intra_eu", eu_vat_rate: "21", supply_nature: "goods", invoice_date: @in_q)
    @hub.expenses.create!(name: "Publicité IE", amount_excl_vat_euros: "20", vat_rate: "intracom", status: "paid",
                          billing_zone: "intra_eu", eu_vat_rate: "21", invoice_date: @in_q)
    @hub.expenses.create!(name: "Logiciel US", amount_excl_vat_euros: "80", vat_rate: "intracom", status: "paid",
                          billing_zone: "extra_eu", eu_vat_rate: "21", invoice_date: @in_q)
    @hub.expenses.create!(name: "Hôtel NL", amount_excl_vat_euros: "90", vat_rate: "intracom", status: "paid",
                          billing_zone: "intra_eu", eu_vat_rate: "0", invoice_date: @in_q)
    @unchecked = @hub.expenses.create!(name: "Godets NL", amount_excl_vat_euros: "100", vat_rate: "intracom", status: "paid",
                                       expense_type: "merchandise", billing_zone: "intra_eu", invoice_date: @in_q)
    @hub.expenses.create!(name: "Planifiée", amount_excl_vat_euros: "777", vat_rate: "21", status: "planned",
                          expense_type: "services_and_goods", invoice_date: @in_q)

    @vat = VatReturn.new(@hub, @quarter)
  end

  test "sorties : bases HT par taux, exemptées en 00, services intracom en 44, hors champ à part" do
    assert_equal 100_000, @vat.grid_03 # 1000 € à 21 %
    assert_equal 20_000,  @vat.grid_01 # 200 € à 6 %
    assert_equal 0,       @vat.grid_02
    assert_equal 50_000,  @vat.grid_00 # formation exemptée (article 44)
    assert_equal 15_000,  @vat.grid_44
    assert_equal 34_000,  @vat.out_of_scope_total # cotisation + subside : aucune grille
    assert_equal 21_000 + 1_200, @vat.grid_54 # TVA des sorties
  end

  test "entrées : achats en 81/82, autoliquidation en 86 (biens), 88 (services UE), 87 (hors UE)" do
    assert_equal 30_000 + 10_000, @vat.grid_81 # terreau + godets (marchandises)
    assert_equal 40_000 + 5_000 + 2_000 + 8_000 + 9_000, @vat.grid_82 # la planifiée est exclue
    assert_equal 5_000, @vat.grid_86
    assert_equal 2_000, @vat.grid_88
    assert_equal 8_000, @vat.grid_87
  end

  test "taxes : autoliquidation au taux saisi, solde 71/72" do
    assert_equal 1_050 + 420, @vat.grid_55 # 21 % de 50 € et de 20 €
    assert_equal 1_680, @vat.grid_56       # 21 % de 80 €
    assert_equal 6_300 + 8_400 + 1_050 + 420 + 1_680, @vat.grid_59
    assert_equal @vat.grid_54 + @vat.grid_55 + @vat.grid_56 - @vat.grid_59, @vat.balance
    assert_equal @vat.balance, @vat.grid_71
    assert_equal 0, @vat.grid_72
  end

  test "grids ne garde que les grilles non nulles, soldes compris" do
    grids = @vat.grids
    assert_equal 100_000, grids["03"]
    assert_equal @vat.balance, grids["71"]
    assert_not grids.key?("02")
    assert_not grids.key?("72")
  end

  test "notes de crédit (importées, montants négatifs) : délivrées en 49/64, reçues en 85/63" do
    @hub.revenues.create!(name: "Avoir", vat_rate: "21", status: "received", date: @in_q, preserve_totals: true,
                          amount_excl_vat_cents: -10_000, vat_cents: -2_100, total_incl_vat_cents: -12_100)
    @hub.expenses.create!(name: "Avoir fournisseur", vat_rate: "21", status: "paid", invoice_date: @in_q, preserve_totals: true,
                          amount_excl_vat_cents: -5_000, vat_cents: -1_050, total_incl_vat_cents: -6_050)
    vat = VatReturn.new(@hub, @quarter)
    assert_equal 10_000, vat.grid_49
    assert_equal 2_100, vat.grid_64
    assert_equal 100_000, vat.grid_03 # la base reste positive
    assert_equal 5_000, vat.grid_85
    assert_equal 1_050, vat.grid_63
    assert_equal vat.grid_54 + vat.grid_55 + vat.grid_56 + vat.grid_63 - vat.grid_59 - vat.grid_64, vat.balance
  end

  # 2026-10-22 — facture Technologue : travaux immobiliers d'un entrepreneur belge,
  # facturés à 0 % avec la mention « autoliquidation » (régime du cocontractant).
  test "autoliquidation belge (cocontractant) : base en 87, TVA en 56 et en 59, solde inchangé" do
    before = @vat.balance
    @hub.expenses.create!(name: "Travaux Technologue", amount_excl_vat_euros: "2000", vat_rate: "0", status: "paid",
                          billing_zone: "belgium", eu_vat_rate: "21", invoice_date: @in_q)
    vat = VatReturn.new(@hub, @quarter)
    assert_equal 8_000 + 200_000, vat.grid_87
    assert_equal 1_680 + 42_000, vat.grid_56
    assert_equal @vat.grid_59 + 42_000, vat.grid_59
    assert_equal @vat.grid_82 + 200_000, vat.grid_82
    assert_equal @vat.grid_88, vat.grid_88
    assert_equal before, vat.balance
  end

  test "une pièce belge sans taux d'autoliquidation n'entre pas en 87 et n'est pas à vérifier" do
    belgian = @hub.expenses.create!(name: "Électricien", amount_excl_vat_euros: "100", vat_rate: "21", status: "paid",
                                  invoice_date: @in_q)
    vat = VatReturn.new(@hub, @quarter)
    assert_equal 8_000, vat.grid_87
    assert_not_includes vat.record_issues(belgian).map { |i| i[:key] }, :reverse_charge
  end

  test "ventilation par taux ne liste que les taux mouvementés" do
    rates = @vat.rate_breakdown.map { |r| r[:rate] }
    assert_includes rates, "21"
    assert_includes rates, "6"
    assert_includes rates, "exempt"
    assert_includes rates, "intracom"
    assert_not_includes rates, "12"
  end

  test "contrôles : brouillons, planifiées, justificatifs, pièce étrangère sans taux" do
    keys = @vat.completeness_checks.map { |c| c[:key] }
    assert_includes keys, :draft_revenues
    assert_includes keys, :planned_expenses
    assert_includes keys, :missing_documents
    check = @vat.completeness_checks.find { |c| c[:key] == :reverse_charge_to_verify }
    assert_equal [ @unchecked.id ], check[:items].map(&:id) # « 0 % » (hôtel) dit qu'il n'y a rien à autoliquider
    assert_not @vat.ready?
  end

  test "échéance : le 25 du mois qui suit le trimestre" do
    assert_equal Date.new(2026, 7, 25), @quarter.due_on
    assert_equal Date.new(2027, 1, 25), VatReturn::Quarter.new(2026, 4).due_on
  end

  test "quarters_for couvre des premières données à aujourd'hui, récent d'abord" do
    quarters = VatReturn.quarters_for(@hub)
    assert_operator quarters.size, :>=, 1
    assert_equal quarters.max_by { |q| [ q.year, q.number ] }.key, quarters.first.key
  end

  test "Quarter.from_key valide le format" do
    assert_equal "2026-T2", VatReturn::Quarter.from_key("2026-T2").key
    assert_nil VatReturn::Quarter.from_key("n'importe quoi")
    assert_nil VatReturn::Quarter.from_key("2026-T5")
  end
end
