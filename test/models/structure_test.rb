require "test_helper"

# Administratio — structures juridiques : défaut unique, régime TVA, isolation,
# défaut automatique sur les pièces, déclaration TVA scopée à la structure.
class StructureTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  test "une seule structure par défaut par hub" do
    yggdrasil = structures(:yggdrasil)
    yggdrasil.update!(default: true)
    assert_not structures(:semisto_asbl).reload.default?
    assert yggdrasil.reload.default?
  end

  test "une pièce sans structure explicite reçoit la structure par défaut du hub" do
    e = @hub.expenses.create!(name: "X", amount_excl_vat_euros: "10", vat_rate: "21", status: "paid")
    assert_equal structures(:semisto_asbl), e.structure
    r = @hub.revenues.create!(name: "Y", amount_excl_vat_euros: "10", vat_rate: "0", status: "received")
    assert_equal structures(:semisto_asbl), r.structure
  end

  test "une structure d'un autre hub est refusée" do
    e = @hub.expenses.new(name: "X", amount_excl_vat_euros: "10", vat_rate: "21",
                          status: "paid", structure: structures(:catalunya_default))
    assert_not e.valid?
  end

  test "la déclaration TVA ne compte que les pièces de SA structure" do
    quarter = VatReturn::Quarter.from_key("2026-T2")
    date = Date.new(2026, 5, 10)
    @hub.revenues.create!(name: "Semisto", amount_excl_vat_euros: "1000", vat_rate: "21", status: "received", date: date)
    @hub.revenues.create!(name: "Pépinière Yggdrasil", amount_excl_vat_euros: "500", vat_rate: "0",
                          status: "received", date: date, structure: structures(:yggdrasil))

    semisto = VatReturn.new(@hub, quarter) # structure par défaut
    assert_equal 100_000, semisto.grid_03
    assert_equal 0, semisto.out_of_scope_total # la pièce Yggdrasil n'y entre pas
    assert_not semisto.franchise?

    yggdrasil = VatReturn.new(@hub, quarter, structure: structures(:yggdrasil))
    assert yggdrasil.franchise?
    assert_equal 50_000, yggdrasil.revenues_ht_total
    assert_equal 0, yggdrasil.grid_03
  end

  test "pas de suppression d'une structure portant des pièces" do
    e = @hub.expenses.create!(name: "X", amount_excl_vat_euros: "10", vat_rate: "21", status: "paid")
    assert_not e.structure.destroy
  end
end
