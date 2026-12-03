require "test_helper"

# Les montants d'une recette (HT, montant saisi, contribution, lignes) se lisent
# comme ceux d'une dépense (`MontantsSaisis`) : les milliers se lisent, ce qui ne
# se lit pas refuse la recette au lieu de l'enregistrer à 0 €.
class RevenueMontantSaisiTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  def recette(**attrs)
    @hub.revenues.build(name: "Facture design", vat_rate: "21", status: "draft", date: Date.current, **attrs)
  end

  test "Revenue#amount_excl_vat_euros= lit les milliers et refuse l'illisible" do
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |saisie, cents|
      assert_equal cents, recette(amount_excl_vat_euros: saisie).tap(&:save!).amount_excl_vat_cents, saisie
    end
    piece = @hub.revenues.create!(name: "Facture design", vat_rate: "21", status: "draft", date: Date.current, amount_excl_vat_euros: "100")
    [ "abc", "1.234" ].each do |saisie|
      piece.amount_excl_vat_euros = saisie
      assert_not piece.valid?, saisie
      assert piece.errors.added?(:amount_excl_vat_euros, :montant_illisible), saisie
    end
    assert_equal 10_000, piece.reload.amount_excl_vat_cents
  end

  test "Revenue#amount_euros= (HT ou TTC saisi) lit les milliers et refuse l'illisible" do
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |saisie, cents|
      piece = recette(vat_included: true, amount_euros: saisie).tap(&:save!)
      assert_equal cents, piece.total_incl_vat_cents, saisie
    end
    piece = recette(amount_euros: "abc")
    assert_not piece.valid?
    assert piece.errors.added?(:amount_euros, :montant_illisible)
  end

  test "Revenue#contribution_euros= lit les milliers et refuse l'illisible" do
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |saisie, cents|
      piece = recette(amount_excl_vat_euros: "20000", contribution_euros: saisie).tap(&:save!)
      assert_equal cents, piece.contribution_cents, saisie
    end
    piece = recette(amount_excl_vat_euros: "100", contribution_euros: "abc")
    assert_not piece.valid?
    assert piece.errors.added?(:contribution_euros, :montant_illisible)
    assert_match "1 234,56", piece.errors.full_messages.to_sentence
  end

  test "RevenueLine#amount_euros= lit les milliers, garde le signe d'un avoir et refuse l'illisible" do
    { "1 234,56" => 123_456, "12.345,67" => 1_234_567 }.each do |saisie, cents|
      piece = recette(lines_attributes: [ { label: "Design", amount_euros: saisie, vat_rate: "21" } ]).tap(&:save!)
      assert_equal cents, piece.amount_excl_vat_cents, saisie
    end
    piece = recette(lines_attributes: [ { label: "Design", amount_euros: "abc", vat_rate: "21" } ])
    assert_not piece.valid?
    assert piece.lines.first.errors.added?(:amount_euros, :montant_illisible)
    assert_equal(-1250, RevenueLine.new(amount_euros: "-12,50").amount_excl_vat_cents)
  end
end
