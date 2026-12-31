require "test_helper"

# ISC-223 (reformulé — décision #676) : Billit émet, Terranova contrôle.
# Le numéro de pièce importé est unique par hub — au premier import comme au
# rejeu ; deux hubs peuvent en revanche porter le même numéro (séquences
# distinctes chez Billit par structure).
class ExternalRefUniquenessTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @other_one = hubs(:catalunya)
  end

  test "deux recettes au même numéro dans le même hub : refusé" do
    Revenue.create!(base_attrs(@hub).merge(external_ref: "FAC-2026-041"))
    duplicate = Revenue.new(base_attrs(@hub).merge(external_ref: "FAC-2026-041"))
    assert_not duplicate.valid?
    assert duplicate.errors[:external_ref].any?
  end

  test "le même numéro dans un AUTRE hub : permis (séquences distinctes)" do
    Revenue.create!(base_attrs(@hub).merge(external_ref: "FAC-2026-042"))
    assert Revenue.new(base_attrs(@other_one).merge(external_ref: "FAC-2026-042")).valid?
  end

  test "sans numéro (comptoir, saisie manuelle) : jamais bloqué" do
    Revenue.create!(base_attrs(@hub))
    assert Revenue.new(base_attrs(@hub)).valid?
  end

  test "les dépenses portent la même règle" do
    Expense.create!(hub: @hub, name: "Achat A", category: "general", expense_type: "services_and_goods",
                    vat_rate: "21", billing_zone: "belgium", payment_type: "bank_transfer",
                    invoice_date: Date.new(2026, 8, 1), amount_excl_vat_cents: 1000, vat_cents: 210, total_incl_vat_cents: 1210, status: "paid", external_ref: "ACH-77")
    duplicate = Expense.new(hub: @hub, name: "Achat B", category: "general", expense_type: "services_and_goods",
                          vat_rate: "21", billing_zone: "belgium", payment_type: "bank_transfer",
                          invoice_date: Date.new(2026, 8, 2), amount_excl_vat_cents: 500, vat_cents: 105,
                          total_incl_vat_cents: 605, status: "paid", external_ref: "ACH-77")
    assert_not duplicate.valid?
  end

  private

  def base_attrs(hub)
    { hub: hub, name: "Recette", category: "other", vat_rate: "21",
      payment_method: "bank_transfer", date: Date.new(2026, 8, 1),
      amount_excl_vat_cents: 1000, vat_cents: 210, total_incl_vat_cents: 1210,
      status: "confirmed" }
  end
end
