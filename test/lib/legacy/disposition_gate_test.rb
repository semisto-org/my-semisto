require "test_helper"
require "tempfile"
require Rails.root.join("lib", "legacy_disposition_gate")

# Gate ISC-250 (SEQUENCING Phase 10.1) : zéro modèle legacy sans disposition.
class LegacyDispositionGateTest < ActiveSupport::TestCase
  setup { @gate = LegacyDispositionGate.new }

  test "les 158 modèles legacy sont couverts" do
    assert_equal 158, LegacyDispositionGate::MODELS.size
    assert_equal LegacyDispositionGate::MODELS.uniq, LegacyDispositionGate::MODELS,
      "doublon dans le manifest"
  end

  test "chaque modèle legacy a une ligne de disposition" do
    absent = @gate.missing
    assert_empty absent,
      "modèles sans disposition dans docs/legacy-disposition.md :\n  #{absent.join("\n  ")}"
  end

  test "verify! passe et rapporte zéro orphelin" do
    summary = @gate.verify!
    assert_equal 158, summary[:models]
    assert_equal 0, summary[:missing]
  end

  test "verify! lève si un modèle perd sa disposition" do
    doc = LegacyDispositionGate::MODELS.reject { |m| m == "wallet" }
      .map { |m| "| `#{m}` | t | 0 | archive-gel | x | — |" }.join("\n")
    file = Tempfile.new([ "disposition", ".md" ])
    file.write(doc)
    file.close
    gate = LegacyDispositionGate.new(doc_path: file.path)
    error = assert_raises(RuntimeError) { gate.verify! }
    assert_match(/wallet/, error.message)
  ensure
    file&.unlink
  end

  test "borne de mot : un id namespacé ne satisfait pas l'id racine" do
    # `plant/note` seul ne doit PAS disposer du modèle racine `note`.
    gate = LegacyDispositionGate.new(doc_path: fixture_doc("| `plant/note` | t | 1 | migré ✓ | x | — |"))
    refute gate.model_disposed?("note"), "faux positif : plant/note satisfait note"
    assert gate.model_disposed?("plant/note")
  end

  private

  def fixture_doc(content)
    file = Tempfile.new([ "disposition", ".md" ])
    file.write(content)
    file.close
    @fixtures ||= []
    @fixtures << file
    file.path
  end

  teardown { @fixtures&.each(&:unlink) }
end
