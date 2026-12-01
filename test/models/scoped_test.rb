require "test_helper"

# ISC-204 — les trois régimes de scope (hub / global / member) sont déclarés par
# modèle et enforced modèle+DB, jamais seulement au contrôleur (l'API polymorphe
# passe par les modèles). Ces tests prouvent la déclaration, l'introspection et le
# refus de création mal-scopée dans les deux sens.
class ScopedTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
  end

  test "les trois régimes de scope sont figés" do
    assert_equal %i[hub global member], Scoped::REGIMES
  end

  # ── Introspection ────────────────────────────────────────────────────────
  test "un modèle hub-scopé expose son régime" do
    assert_equal :hub, Project.scope_regime
    assert Project.hub_scoped?
    assert_not Project.global_scoped?
    assert_nil Project.scope_regime_via
  end

  test "Recording est hub-scopé via son bucket (racine de spine)" do
    assert_equal :hub, Recording.scope_regime
    assert_equal :bucket, Recording.scope_regime_via
  end

  test "un modèle global expose son régime et ne porte aucun hub_id" do
    assert_equal :global, User.scope_regime
    assert User.global_scoped?
    assert_not User.hub_scoped?
    assert_not User.column_names.include?("hub_id"), "un modèle global n'a pas de colonne hub_id"
  end

  test "les modèles à hub_id nullable par design sont hub-scopés mais optionnels" do
    assert ApiToken.hub_scoped?
    assert ApiToken.scope_regime_optional?
    assert NovaSkillRepo.hub_scoped?
    assert NovaSkillRepo.scope_regime_optional?
  end

  test "un modèle non déclaré renvoie nil (recordable/annexe hérité)" do
    assert_nil Comment.scope_regime # recordable — hérite le scope via la spine
    assert_nil Session.scope_regime # annexe — hérite le scope via son user
  end

  # ── Enforcement, sens 1 : un modèle hub-scopé refuse un hub non résoluble ──
  test "un modèle hub-scopé refuse la création sans hub" do
    project = Project.new(name: "X", kind: "circle", access: "invite_only")
    assert_not project.valid?
    assert project.errors[:hub].present?, "le hub doit être requis au niveau modèle"
  end

  test "tous les modèles :hub (hors via/optionnel) exigent leur hub au niveau modèle" do
    Rails.application.eager_load!
    hub_models = ApplicationRecord.descendants.select do |model|
      model.hub_scoped? && model.scope_regime_via.nil? && !model.scope_regime_optional?
    end
    assert_operator hub_models.size, :>=, 10, "les modèles hub-scopés doivent être déclarés"

    hub_models.each do |model|
      record = model.new
      record.valid?
      assert record.errors[:hub].present?, "#{model.name} devrait exiger un hub (belongs_to requis)"
    end
  end

  # ── Enforcement, sens 2 : un modèle global refuse un hub_id ────────────────
  # Probe jetable sur une table qui PORTE un hub_id : prouve que le guard modèle
  # rejette l'assignation d'un hub sur une ligne globale (ISC-204).
  test "un modèle global refuse un hub_id même quand la colonne existe" do
    probe = Class.new(ApplicationRecord) do
      self.table_name = "tags"
      def self.name = "GlobalScopeProbe"
      scope_regime :global
    end

    record = probe.new(hub_id: @hub.id)
    assert_not record.valid?
    assert record.errors[:hub_id].present?, "un modèle global doit refuser un hub_id"
  end

  test "scope_regime rejette un régime inconnu" do
    assert_raises(ArgumentError) do
      Class.new(ApplicationRecord) do
        self.table_name = "tags"
        def self.name = "BadRegimeProbe"
        scope_regime :galaxy
      end
    end
  end
end
