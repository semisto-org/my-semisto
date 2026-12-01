require "test_helper"

class NovaSkillsTest < ActiveSupport::TestCase
  # Minimal class-method stub (this Minitest build ships without minitest/mock).
  def stub_cm(obj, name, impl)
    sc = obj.singleton_class
    original = sc.instance_method(name)
    sc.send(:define_method, name) { |*a, **k| impl.respond_to?(:call) ? impl.call(*a, **k) : impl }
    yield
  ensure
    sc.send(:define_method, name, original)
  end

  setup do
    @hub = hubs(:wallonie)
    @other = hubs(:catalunya)
  end

  test "load returns empty string when no skill repos are configured" do
    assert_equal "", NovaSkills.load(@hub)
  end

  # ISC-34 — global repos + the hub's own are in scope; another hub's are not.
  test "for_hub includes global and hub-specific repos, excludes other hubs" do
    global = NovaSkillRepo.create!(repo_url: "https://github.com/semisto/nova-skills")
    mine   = NovaSkillRepo.create!(hub: @hub, repo_url: "https://github.com/semisto/wallonie-skills")
    theirs = NovaSkillRepo.create!(hub: @other, repo_url: "https://github.com/semisto/catalunya-skills")

    scoped = NovaSkillRepo.for_hub(@hub)
    assert_includes scoped, global
    assert_includes scoped, mine
    refute_includes scoped, theirs
  end

  test "load is graceful when a repo is unreachable" do
    NovaSkillRepo.create!(hub: @hub, repo_url: "https://github.com/semisto/nova-skills")
    stub_cm(NovaSkills, :list_skill_files, []) do
      assert_equal "", NovaSkills.load(@hub)
    end
  end

  test "load injects fetched skill markdown into the prompt blob" do
    NovaSkillRepo.create!(hub: @hub, repo_url: "https://github.com/semisto/nova-skills")
    stub_cm(NovaSkills, :skills_for, "## Design permaculturel\nGuilde des trois sœurs.") do
      blob = NovaSkills.load(@hub)
      assert_match(/Compétences chargées/, blob)
      assert_match(/trois sœurs/, blob)
    end
  end
end
