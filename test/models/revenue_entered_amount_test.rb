require "test_helper"

# Les montants d'une recette (HT, montant saisi, contribution, lignes) se lisent
# comme ceux d'une dépense (`EnteredAmounts`) : les milliers se lisent, ce qui ne
# se lit pas refuse la recette au lieu de l'enregistrer à 0 €.
class RevenueEnteredAmountTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  def revenue(**attrs)
    @hub.revenues.build(name: "Facture design", vat_rate: "21", status: "draft", date: Date.current, **attrs)
  end

  test "Revenue#amount_excl_vat_euros= lit les milliers et refuse l'illisible" do
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |input, cents|
      assert_equal cents, revenue(amount_excl_vat_euros: input).tap(&:save!).amount_excl_vat_cents, input
    end
    record = @hub.revenues.create!(name: "Facture design", vat_rate: "21", status: "draft", date: Date.current, amount_excl_vat_euros: "100")
    [ "abc", "1.234" ].each do |input|
      record.amount_excl_vat_euros = input
      assert_not record.valid?, input
      assert record.errors.added?(:amount_excl_vat_euros, :montant_illisible), input
    end
    assert_equal 10_000, record.reload.amount_excl_vat_cents
  end

  test "Revenue#amount_euros= (HT ou TTC saisi) lit les milliers et refuse l'illisible" do
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |input, cents|
      the_record = revenue(vat_included: true, amount_euros: input).tap(&:save!)
      assert_equal cents, the_record.total_incl_vat_cents, input
    end
    record = revenue(amount_euros: "abc")
    assert_not record.valid?
    assert record.errors.added?(:amount_euros, :montant_illisible)
  end

  test "Revenue#contribution_euros= lit les milliers et refuse l'illisible" do
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |input, cents|
      the_record = revenue(amount_excl_vat_euros: "20000", contribution_euros: input).tap(&:save!)
      assert_equal cents, the_record.contribution_cents, input
    end
    record = revenue(amount_excl_vat_euros: "100", contribution_euros: "abc")
    assert_not record.valid?
    assert record.errors.added?(:contribution_euros, :montant_illisible)
    assert_match "1 234,56", record.errors.full_messages.to_sentence
  end

  test "RevenueLine#amount_euros= lit les milliers, garde le signe d'un avoir et refuse l'illisible" do
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |input, cents|
      the_record = revenue(lines_attributes: [ { label: "Design", amount_euros: input, vat_rate: "21" } ]).tap(&:save!)
      assert_equal cents, the_record.amount_excl_vat_cents, input
    end
    record = revenue(lines_attributes: [ { label: "Design", amount_euros: "abc", vat_rate: "21" } ])
    assert_not record.valid?
    assert record.lines.first.errors.added?(:amount_euros, :montant_illisible)
    assert_equal(-1250, RevenueLine.new(amount_euros: "-12,50").amount_excl_vat_cents)
  end
end
