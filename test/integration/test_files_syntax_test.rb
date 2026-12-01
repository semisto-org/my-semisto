require "test_helper"

# Garde-fou (leçon du 2026-07-23) : un fichier de test avec une erreur de syntaxe
# est silencieusement SAUTÉ par le runner — ses tests ne tournent plus et la suite
# reste verte. Ce test échoue si un fichier de test ne compile pas.
class TestFilesSyntaxTest < ActiveSupport::TestCase
  test "every test file parses" do
    broken = Dir[Rails.root.join("test/**/*_test.rb")].reject do |file|
      RubyVM::InstructionSequence.compile_file(file)
      true
    rescue SyntaxError
      false
    end
    assert_empty broken, "Fichiers de test en erreur de syntaxe (leurs tests ne tournent PAS) : #{broken.join(', ')}"
  end
end
