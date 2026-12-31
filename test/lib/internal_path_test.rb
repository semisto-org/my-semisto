require "test_helper"

class InternalPathTest < ActiveSupport::TestCase
  test "un chemin de l'application passe tel quel" do
    [ "/administratio/vat", "/administratio/vat?quarter=2026-Q3&structure_id=4", "/app/administration/expenses#record" ].each do |path|
      assert_equal path, InternalPath.on_dark(path)
    end
  end

  test "ce qui sortirait de l'application est refusé" do
    [ "//evil.example", "/\\evil.example", "/\\/evil.example", "/\t/evil.example", "/\n/evil.example", "/ /evil.example",
      "https://evil.example", "javascript:alert(1)", "evil.example", "", nil ].each do |value|
      assert_nil InternalPath.on_dark(value), value.inspect
    end
  end
end
