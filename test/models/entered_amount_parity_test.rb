require "test_helper"

# Le front et le serveur lisent un montant tapé de la même façon : les cas de
# frontend/src/lib/enteredAmount.cas.json passent ici par `EnteredAmount.cents`
# et, côté front, par `lireMontant` (frontend/src/lib/enteredAmount.test.ts).
class EnteredAmountParityTest < ActiveSupport::TestCase
  CASES = JSON.parse(Rails.root.join("frontend/src/lib/enteredAmount.cas.json").read).fetch("cas")

  test "les cas partagés avec le front" do
    assert_operator CASES.size, :>=, 30
    CASES.each do |text, expected|
      read = EnteredAmount.cents(text)
      if expected.nil?
        assert_nil read, "« #{text} » ne devrait pas se lire"
      else
        assert_equal expected, read, "« #{text} »"
      end
    end
  end
end
