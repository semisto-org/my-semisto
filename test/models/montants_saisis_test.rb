require "test_helper"

# Relecture compta #79 : les lignes multi-taux et les ventilations lisent leurs
# montants comme la pièce (`MontantsSaisis`). « 1 234,56 » n'est plus enregistré
# à 0 €, et ce qui ne se lit pas refuse la pièce au lieu de valoir 0.
class MontantsSaisisTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @projet = Project.create!(hub: @hub, name: "Jardin-forêt communal", kind: "circle", creator: @user)
  end

  test "ExpenseLine#amount_euros= lit les milliers et refuse l'illisible" do
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |saisie, cents|
      piece = @hub.expenses.create!(name: "Facture mixte", status: "paid",
                                    lines_attributes: [ { label: "Biens", amount_euros: saisie, vat_rate: "6" } ])
      assert_equal cents, piece.lines.first.amount_excl_vat_cents, saisie
      assert_equal cents, piece.amount_excl_vat_cents, saisie
    end

    piece = @hub.expenses.build(name: "Facture mixte", status: "paid",
                                lines_attributes: [ { label: "Biens", amount_euros: "abc", vat_rate: "6" } ])
    assert_not piece.valid?
    assert piece.lines.first.errors.added?(:amount_euros, :montant_illisible)
    assert_raises(ActiveRecord::RecordInvalid) { piece.save! }
  end

  test "une ligne existante saisie illisible refuse la pièce entière (l'autosave la valide)" do
    piece = @hub.expenses.create!(name: "Facture mixte", status: "paid",
                                  lines_attributes: [ { label: "Biens", amount_euros: "100", vat_rate: "6" } ])
    ligne = piece.lines.first
    assert_not piece.update(lines_attributes: [ { id: ligne.id, amount_euros: "1.234" } ])
    assert piece.lines.first.errors.added?(:amount_euros, :montant_illisible)
    assert_equal 10_000, ligne.reload.amount_excl_vat_cents
  end

  test "ExpenseAllocation#amount_euros= lit les milliers et refuse l'illisible" do
    piece = @hub.expenses.create!(name: "Semences", amount_excl_vat_euros: "20 000", vat_rate: "6", status: "paid")
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |saisie, cents|
      ventilation = piece.allocations.build(project: @projet, amount_euros: saisie)
      assert ventilation.valid?, ventilation.errors.full_messages.to_sentence
      assert_equal cents, ventilation.amount_cents, saisie
      piece.allocations.delete(ventilation)
    end

    ventilation = piece.allocations.build(project: @projet, amount_euros: "abc")
    assert_not ventilation.valid?
    assert ventilation.errors.added?(:amount_euros, :montant_illisible)
    assert_not piece.valid?
  end

  test "RevenueAllocation#amount_euros= lit les milliers et refuse l'illisible" do
    recette = @hub.revenues.create!(name: "Facture design", amount_excl_vat_euros: "20000", vat_rate: "21",
                                    status: "draft", date: Date.current)
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |saisie, cents|
      ventilation = recette.allocations.build(project: @projet, amount_euros: saisie)
      assert ventilation.valid?, ventilation.errors.full_messages.to_sentence
      assert_equal cents, ventilation.amount_cents, saisie
      recette.allocations.delete(ventilation)
    end

    ventilation = recette.allocations.build(project: @projet, amount_euros: "abc")
    assert_not ventilation.valid?
    assert ventilation.errors.added?(:amount_euros, :montant_illisible)
    assert_not recette.valid?
  end

  test "une saisie corrigée efface l'erreur, une saisie vide vaut 0" do
    ventilation = ExpenseAllocation.new(amount_euros: "abc")
    ventilation.amount_euros = "12,50"
    ventilation.valid?
    assert_not ventilation.errors.added?(:amount_euros, :montant_illisible)
    assert_equal 1250, ventilation.amount_cents
    ventilation.amount_euros = ""
    assert_equal 0, ventilation.amount_cents
  end
end
