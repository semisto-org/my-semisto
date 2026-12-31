require "test_helper"

# Mémoire d'équipe — Nova PROPOSE un savoir, un admin du hub le valide.
# Tant qu'il n'est pas validé, il n'entre dans aucun prompt.
class NovaTeamMemoryTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @human = users(:one)
    @tools = NovaTools.new(hub: @hub, actor: User.nova, human: @human)
  end

  def propose(title = "Tarif régie 2026", body = "80 € TVAC de l'heure.\n\nDécidé en AG.")
    @tools.execute("propose_knowledge", { "title" => title, "body" => body })
  end

  test "l'outil est offert" do
    assert_includes @tools.definitions.map { |d| d[:name] }, "propose_knowledge"
  end

  test "un savoir proposé naît en attente, coupé, rattaché au hub et à la personne" do
    assert_difference -> { NovaSkill.count }, 1 do
      assert_match "proposé", propose
    end
    skill = NovaSkill.order(:id).last
    assert skill.pending
    assert_not skill.enabled
    assert_equal @hub, skill.hub
    assert_equal @human, skill.proposed_by
    assert_match "80 € TVAC", skill.plain_body
    assert_match "Décidé en AG", skill.plain_body
  end

  test "en attente, il n'entre pas dans le prompt ; validé, il y entre" do
    propose
    skill = NovaSkill.order(:id).last
    assert_not_includes NovaSkill.for_hub(@hub), skill
    assert_no_match "Tarif régie 2026", NovaSkills.load(@hub)

    skill.mark_valid!
    assert skill.enabled
    assert_not skill.pending
    assert_includes NovaSkill.for_hub(@hub), skill
  end

  test "une proposition ne s'active pas sans être validée" do
    propose
    skill = NovaSkill.order(:id).last
    assert_not skill.update(enabled: true)
  end

  test "pas de doublon de titre" do
    propose
    assert_no_difference -> { NovaSkill.count } do
      assert_match "existe déjà", propose("tarif régie 2026")
    end
  end

  test "le nombre de propositions en attente est borné" do
    NovaSkill::MAX_PROPOSALS.times { |i| propose("Savoir #{i}", "Contenu #{i}") }
    assert_no_difference -> { NovaSkill.count } do
      assert_match "attendent déjà", propose("Un de trop", "Contenu")
    end
  end

  test "le HTML du modèle est échappé" do
    propose("Piège", "<script>alert(1)</script>")
    assert_no_match "<script>", NovaSkill.order(:id).last.body.to_s
  end
end
