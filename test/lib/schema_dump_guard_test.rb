require "test_helper"

# #1250 — LA RÈGLE RETENUE, VÉRIFIÉE : `db/schema.rb` ne se dumpe pas depuis
# `terranova_2026_development`.
#
# Deux choses à prouver, et la seconde est la vraie : (1) la décision, qui est
# une fonction pure ; (2) le BRANCHEMENT, c'est-à-dire qu'un appel réel à
# `ActiveRecord::Tasks::DatabaseTasks.dump_schema` lève. Une garde correcte mais
# débranchée ne garde rien — c'est exactement ce qui manquait le 2026-09-16.
class SchemaDumpGuardTest < ActiveSupport::TestCase
  Configuration = Struct.new(:database)

  test "le dump depuis la base de dév partagée est refusé, et le message dit quoi taper" do
    message = SchemaDumpGuard.refusal(base_name: "terranova_2026_development", autorise: nil)

    assert_not_nil message
    assert_includes message, "terranova_2026_development"
    assert_includes message, "bin/schema-dump"
    assert_includes message, "TN_BASE_DEV"
  end

  test "le dump depuis une base jetable ou personnelle passe" do
    assert_nil SchemaDumpGuard.refusal(base_name: "terranova_2026_test_wt_1250_ab12_schema", autorise: nil)
    assert_nil SchemaDumpGuard.refusal(base_name: "terranova_2026_dev_michael", autorise: nil)
    assert_nil SchemaDumpGuard.refusal(base_name: "terranova_2026_production", autorise: nil)
  end

  test "TN_DUMP_SCHEMA_AUTORISE=1 lève le refus" do
    assert_nil SchemaDumpGuard.refusal(base_name: "terranova_2026_development", autorise: "1")
    assert_not_nil SchemaDumpGuard.refusal(base_name: "terranova_2026_development", autorise: "0")
  end

  # ── Le branchement ────────────────────────────────────────────────────────

  test "l'interception est posée sur le seul point d'écriture de db/schema.rb" do
    assert_includes ActiveRecord::Tasks::DatabaseTasks.singleton_class.ancestors,
                    SchemaDumpGuard::Interception
  end

  test "un appel réel à dump_schema sur la base partagée lève avant d'écrire quoi que ce soit" do
    fingerprint = Digest::SHA256.file(Rails.root.join("db/schema.rb")).hexdigest

    error = assert_raises(SchemaDumpGuard::Refusal) do
      ActiveRecord::Tasks::DatabaseTasks.dump_schema(Configuration.new("terranova_2026_development"))
    end

    assert_includes error.message, "bin/schema-dump"
    assert_equal fingerprint, Digest::SHA256.file(Rails.root.join("db/schema.rb")).hexdigest,
                 "db/schema.rb ne doit pas avoir été touché"
  end
end
