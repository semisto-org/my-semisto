require "test_helper"
require "rake"

# `semos:ouvrir` — l'interrupteur des Semos d'un hub (epic #826, D9) : la
# première règle (réglages ratifiés) et les comptes. Simulation par défaut ;
# jamais sur un hub qui a déjà une règle.
class SemosOuvrirTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    Rails.application.load_tasks unless Rake::Task.task_defined?("semos:ouvrir")
  end

  def run_task(confirm: nil, hub: @hub.slug)
    task = Rake::Task["semos:ouvrir"]
    task.reenable
    ENV["CONFIRM"] = confirm
    ENV["HUB"] = hub
    capture_io { task.invoke }.first
  ensure
    ENV.delete("CONFIRM")
    ENV.delete("HUB")
  end

  test "simulation : annonce les réglages, n'écrit rien" do
    sortie = run_task
    assert_match(/SIMULATION/, sortie)
    assert_match(/CONFIRM=oui-ouvrir/, sortie)
    assert_equal 0, SemosPolicy.count
    assert_equal 0, SemosAccount.count
  end

  test "écriture : pose la règle ratifiée et les comptes système, puis refuse de recommencer" do
    run_task(confirm: "oui-ouvrir")

    policy = SemosPolicy.sole
    assert_equal Date.current, policy.effective_from
    assert_equal SemosPolicy::RATIFIED_2026_09_20[:initial_credit_cents], policy.initial_credit_cents
    assert_equal %w[burn community_pot emission], @hub.semos_accounts.where(kind: SemosAccount::SYSTEM_KINDS).pluck(:kind).sort
    assert_equal @hub, Semos::Wallet.hub_for(members(:one_member))

    assert_match(/déjà une règle Semos/, run_task(confirm: "oui-ouvrir"))
    assert_equal 1, SemosPolicy.count
  end
end
