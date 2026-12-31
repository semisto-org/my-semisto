require "test_helper"

# TVA (audit comptable 2026-10-20, priorité 5) — le dépôt inscrit d'une
# déclaration (grilles figées, journal, écart depuis le dépôt) et le fichier
# Intervat du trimestre.
class VatDeclarationTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @structure = structures(:semisto_asbl)
    @structure.update!(address: "Rue du Bocage 12\n5530 Yvoir", email: "admin@semisto.org", phone: "+32 81 12 34 56")
    @quarter = VatReturn::Quarter.new(2026, 3)
    @in_q = Date.new(2026, 8, 10)
    @hub.revenues.create!(name: "Formation", amount_excl_vat_euros: "1000", vat_rate: "21", status: "received", date: @in_q)
    @hub.expenses.create!(name: "Notion", amount_excl_vat_euros: "80", vat_rate: "intracom", status: "paid",
                          billing_zone: "extra_eu", eu_vat_rate: "21", invoice_date: @in_q)
  end

  def vat = VatReturn.new(@hub, @quarter, structure: @structure)

  test "file! fige les grilles du jour et va au journal des pièces" do
    declaration = VatDeclaration.file!(vat, filed_on: Date.new(2026, 10, 20))
    assert_equal({ "03" => 100_000, "54" => 21_000, "56" => 1_680, "59" => 1_680, "71" => 21_000, "82" => 8_000, "87" => 8_000 },
                 declaration.grids)
    assert_equal 21_000, declaration.balance_cents
    assert_not declaration.late?
    assert_equal Date.new(2026, 10, 25), declaration.due_on
    event = FinanceAuditEvent.for_record(declaration).last
    assert_equal [ "created", "Déclaration TVA T3 2026" ], [ event.action, event.piece_reference ]
    assert_equal declaration, vat.declaration
  end

  test "un trimestre ne se dépose qu'une fois, et pas pour une structure en franchise" do
    VatDeclaration.file!(vat, filed_on: Date.new(2026, 10, 20))
    assert_raises(ActiveRecord::RecordInvalid) { VatDeclaration.file!(vat, filed_on: Date.new(2026, 10, 21)) }
    franchise = VatReturn.new(@hub, @quarter, structure: structures(:yggdrasil))
    error = assert_raises(ActiveRecord::RecordInvalid) { VatDeclaration.file!(franchise, filed_on: Date.new(2026, 10, 20)) }
    assert_match "franchise", error.message
  end

  test "drift dit ce qui a bougé depuis le dépôt" do
    declaration = VatDeclaration.file!(vat, filed_on: Date.new(2026, 10, 20))
    assert_empty declaration.drift(vat)
    @hub.revenues.create!(name: "Oubliée", amount_excl_vat_euros: "100", vat_rate: "21", status: "received", date: @in_q)
    drift = declaration.drift(vat)
    assert_equal [ 100_000, 110_000 ], drift["03"]
    assert_equal [ 21_000, 23_100 ], drift["54"]
  end

  test "le fichier Intervat suit le schéma VATConsignment" do
    xml = Nokogiri::XML(VatReturnIntervat.new(vat).to_xml)
    ns = { "v" => VatReturnIntervat::NS, "c" => VatReturnIntervat::NS_COMMON }
    assert_equal "1", xml.at_xpath("/v:VATConsignment/@VATDeclarationsNbr", ns).value
    declarant = xml.at_xpath("//v:Declarant", ns)
    assert_equal "0790631657", declarant.at_xpath("c:VATNumber", ns).text
    assert_equal [ "Rue du Bocage 12", "5530", "Yvoir", "BE", "003281123456" ],
                 %w[Street PostCode City CountryCode Phone].map { |tag| declarant.at_xpath("c:#{tag}", ns).text }
    assert_equal %w[3 2026], %w[Quarter Year].map { |tag| xml.at_xpath("//v:Period/v:#{tag}", ns).text }
    amounts = xml.xpath("//v:Data/v:Amount", ns).to_h { |a| [ a["GridNumber"], a.text ] }
    assert_equal({ "3" => "1000.00", "54" => "210.00", "56" => "16.80", "59" => "16.80", "71" => "210.00", "82" => "80.00", "87" => "80.00" }, amounts)
    assert_equal %w[NO NO], %w[Restitution Payment].map { |a| xml.at_xpath("//v:Ask", ns)[a] }
    assert_nil xml.at_xpath("//v:ClientListingNihil", ns) # seulement au 4e trimestre
  end

  test "le fichier Intervat refuse une structure incomplète ou en franchise" do
    @structure.update!(enterprise_number: "", address: "Yvoir")
    assert_equal %i[vat_number address], VatReturnIntervat.new(vat).missing
    assert_includes VatReturnIntervat.new(VatReturn.new(@hub, @quarter, structure: structures(:yggdrasil))).missing, :franchise
  end
  # 2026-10-22 — un dépôt passé qui a bougé se régularise : 61 en faveur de
  # l'État, 62 en faveur du déclarant, dans le solde et le fichier Intervat.
  test "les régularisations 61/62 entrent dans les grilles, le solde et le fichier Intervat" do
    before = vat.balance
    @hub.vat_adjustments.create!(structure: @structure, year: 2026, quarter: 3, grid: "61", amount_cents: 2_950,
                                 reason: "Écart du T2 2026 après dépôt")
    @hub.vat_adjustments.create!(structure: @structure, year: 2026, quarter: 2, grid: "62", amount_cents: 999, reason: "Autre trimestre")
    assert_equal 2_950, vat.grid_61
    assert_equal 0, vat.grid_62
    assert_equal before + 2_950, vat.balance
    assert_equal 2_950, vat.grids["61"]
    assert_includes VatReturnIntervat.new(vat).to_xml, %(<Amount GridNumber="61">29.50</Amount>)
    assert_includes VatReturnIntervat.new(vat).to_xml, %(<Amount GridNumber="71">#{format("%.2f", (before + 2_950) / 100.0)}</Amount>)

    @hub.vat_adjustments.create!(structure: @structure, year: 2026, quarter: 3, grid: "62", amount_cents: 1_000, reason: "Trop déclaré")
    assert_equal before + 1_950, vat.balance
    event = FinanceAuditEvent.where(auditable_type: "VatAdjustment").last
    assert_equal "Régularisation TVA T3 2026 (grille 62)", event.piece_reference
  end

  test "une régularisation a une grille 61 ou 62, un montant positif et un motif" do
    adj = @hub.vat_adjustments.build(structure: @structure, year: 2026, quarter: 3, grid: "63", amount_cents: -5, reason: "")
    assert_not adj.valid?
    assert_equal %i[grid amount_cents reason].sort, adj.errors.attribute_names.sort
  end
end
