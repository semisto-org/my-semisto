require "test_helper"

class CheminInterneTest < ActiveSupport::TestCase
  test "un chemin de l'application passe tel quel" do
    [ "/administratio/vat", "/administratio/vat?quarter=2026-Q3&structure_id=4", "/app/administration/expenses#piece" ].each do |chemin|
      assert_equal chemin, CheminInterne.sur(chemin)
    end
  end

  test "ce qui sortirait de l'application est refusé" do
    [ "//evil.example", "/\\evil.example", "/\\/evil.example", "/\t/evil.example", "/\n/evil.example", "/ /evil.example",
      "https://evil.example", "javascript:alert(1)", "evil.example", "", nil ].each do |valeur|
      assert_nil CheminInterne.sur(valeur), valeur.inspect
    end
  end
end
