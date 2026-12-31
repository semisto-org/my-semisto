require "test_helper"

# Un montant saisi avec ses milliers se lit juste, et un montant illisible
# refuse la pièce au lieu de l'enregistrer à 0 €.
class ExpenseEnteredAmountTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  test "MontantSaisi lit les milliers et les décimales à la française comme à l'anglaise" do
    {
      "12,50" => 1250, "12.50" => 1250, "1 234,56" => 123_456, "12.345,67" => 1_234_567,
      "1,234.56" => 123_456, "1.234.567" => 123_456_700, "12 €" => 1200, "-3,5" => -350,
      "1 234,56" => 123_456, 12.5 => 1250, 7 => 700
    }.each { |input, cents| assert_equal cents, EnteredAmount.cents(input), input.inspect }
    [ "douze", "12,3,4", "1.2,3.4", "12,", "€" ].each { |input| assert_nil EnteredAmount.cents(input), input }
  end

  # Relecture compta #79 : « 1.234 » n'est pas 1,23 € arrondi (la cellule v1 le
  # refusait). Plus de deux décimales ne se lit pas, au clavier comme en JSON.
  test "MontantSaisi refuse plus de deux décimales, en texte comme en nombre" do
    [ "1.234", "12,345", "0,001", "1 234,567", "12.345,678" ].each { |input| assert_nil EnteredAmount.cents(input), input }
    [ 1.234, 0.005, BigDecimal("12.345"), Float::NAN, Float::INFINITY ].each { |number| assert_nil EnteredAmount.cents(number), number.inspect }
    assert_equal 1234, EnteredAmount.cents(12.34)
    assert_equal 1230, EnteredAmount.cents(BigDecimal("12.30"))
    assert_equal 123_400, EnteredAmount.cents("1.234.00".sub(/\.00\z/, ",00"))
  end

  test "le HT saisi avec trois décimales refuse la pièce au lieu de l'arrondir" do
    record = @hub.expenses.build(name: "Godets", status: "paid", vat_rate: "21", amount_excl_vat_euros: "1.234")
    assert_not record.valid?
    assert record.errors.added?(:amount_excl_vat_euros, :montant_illisible)
  end

  test "le HT saisi avec un séparateur de milliers n'est plus lu 0" do
    record = @hub.expenses.create!(name: "Godets", status: "paid", vat_rate: "21", amount_excl_vat_euros: "12.345,67")
    assert_equal 1_234_567, record.amount_excl_vat_cents
  end

  test "le montant saisi au formulaire (HT ou TTC) lit aussi les milliers" do
    record = @hub.expenses.create!(name: "Godets", status: "paid", vat_rate: "21", vat_included: true, amount_euros: "1 210,00")
    assert_equal 121_000, record.total_incl_vat_cents
    assert_equal 100_000, record.amount_excl_vat_cents
  end

  test "un montant illisible donne une erreur de validation, jamais 0" do
    record = @hub.expenses.create!(name: "Godets", status: "paid", vat_rate: "21", amount_excl_vat_euros: "100")
    record.amount_excl_vat_euros = "douze"
    assert_not record.valid?
    assert_includes record.errors.details[:amount_excl_vat_euros], { error: :montant_illisible }
    assert_match "1 234,56", record.errors.full_messages.to_sentence
    assert_equal 10_000, record.reload.amount_excl_vat_cents

    record.amount_euros = "12,3,4"
    assert_not record.valid?
    assert record.errors.added?(:amount_euros, :montant_illisible)

    # Chaque champ garde son erreur tant qu'il n'est pas corrigé lui-même.
    record.amount_euros = "12,34"
    assert_not record.valid?
    assert_not record.errors.added?(:amount_euros, :montant_illisible)
    record.amount_excl_vat_euros = "12,34"
    assert record.valid?, record.errors.full_messages.to_sentence
  end
end
