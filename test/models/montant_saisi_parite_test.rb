require "test_helper"

# Le front et le serveur lisent un montant tapé de la même façon : les cas de
# frontend/src/lib/enteredAmount.cas.json passent ici par `MontantSaisi.cents`
# et, côté front, par `lireMontant` (frontend/src/lib/enteredAmount.test.ts).
class MontantSaisiPariteTest < ActiveSupport::TestCase
  CAS = JSON.parse(Rails.root.join("frontend/src/lib/enteredAmount.cas.json").read).fetch("cas")

  test "les cas partagés avec le front" do
    assert_operator CAS.size, :>=, 30
    CAS.each do |text, expected|
      read = MontantSaisi.cents(text)
      if expected.nil?
        assert_nil read, "« #{text} » ne devrait pas se lire"
      else
        assert_equal expected, read, "« #{text} »"
      end
    end
  end
end
