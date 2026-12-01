require "test_helper"

# Mémoire d'équipe — Nova PROPOSE un savoir, un admin du hub le valide.
# Tant qu'il n'est pas validé, il n'entre dans aucun prompt.
class NovaMemoireEquipeTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @humain = users(:one)
    @tools = NovaTools.new(hub: @hub, actor: User.nova, human: @humain)
  end

  def proposer(titre = "Tarif régie 2026", corps = "80 € TVAC de l'heure.\n\nDécidé en AG.")
    @tools.execute("propose_knowledge", { "title" => titre, "body" => corps })
  end

  test "l'outil est offert, sauf pendant le triage du Builder" do
    assert_includes @tools.definitions.map { |d| d[:name] }, "propose_knowledge"
    triage = NovaTools.new(hub: @hub, actor: User.nova, builder_request: Object.new)
    assert_not_includes triage.definitions.map { |d| d[:name] }, "propose_knowledge"
  end

  test "un savoir proposé naît en attente, coupé, rattaché au hub et à la personne" do
    assert_difference -> { NovaSkill.count }, 1 do
      assert_match "proposé", proposer
    end
    skill = NovaSkill.order(:id).last
    assert skill.pending
    assert_not skill.enabled
    assert_equal @hub, skill.hub
    assert_equal @humain, skill.proposed_by
    assert_match "80 € TVAC", skill.corps
    assert_match "Décidé en AG", skill.corps
  end

  test "en attente, il n'entre pas dans le prompt ; validé, il y entre" do
    proposer
    skill = NovaSkill.order(:id).last
    assert_not_includes NovaSkill.for_hub(@hub), skill
    assert_no_match "Tarif régie 2026", NovaSkills.load(@hub)

    skill.valider!
    assert skill.enabled
    assert_not skill.pending
    assert_includes NovaSkill.for_hub(@hub), skill
  end

  test "une proposition ne s'active pas sans être validée" do
    proposer
    skill = NovaSkill.order(:id).last
    assert_not skill.update(enabled: true)
  end

  test "pas de doublon de titre" do
    proposer
    assert_no_difference -> { NovaSkill.count } do
      assert_match "existe déjà", proposer("tarif régie 2026")
    end
  end

  test "le nombre de propositions en attente est borné" do
    NovaSkill::MAX_PROPOSITIONS.times { |i| proposer("Savoir #{i}", "Contenu #{i}") }
    assert_no_difference -> { NovaSkill.count } do
      assert_match "attendent déjà", proposer("Un de trop", "Contenu")
    end
  end

  test "le HTML du modèle est échappé" do
    proposer("Piège", "<script>alert(1)</script>")
    assert_no_match "<script>", NovaSkill.order(:id).last.body.to_s
  end
end
