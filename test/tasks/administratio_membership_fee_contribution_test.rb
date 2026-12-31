require "test_helper"
require "rake"

# 2026-10-21 — `administratio:membership_fee_contribution` met la contribution au
# fonctionnement des cotisations existantes à 100 % du montant. Simulation par défaut.
class AdministratioMembershipFeeContributionTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    Rails.application.load_tasks unless Rake::Task.task_defined?("administratio:membership_fee_contribution")
    base = { amount_excl_vat_cents: 6000, vat_rate: "exempt", payment_method: "bank_card", status: "received",
             date: Date.new(2026, 7, 27), received_at: Date.new(2026, 7, 27) }
    @stripe = @hub.revenues.create!(base.merge(name: "Cotisation 2026 — Semisto Wallonie", category: "Cotisations", origine_interne: "cotisation"))
    @manually = @hub.revenues.create!(base.merge(name: "Cotisation Léa", category: "Cotisations"))
    @already = @hub.revenues.create!(base.merge(name: "Cotisation Paul", category: "Cotisations", contribution_cents: 6000))
    @training = @hub.revenues.create!(base.merge(name: "Inscription — Focus", category: "Formations"))
  end

  def run_task(confirm: nil)
    task = Rake::Task["administratio:membership_fee_contribution"]
    task.reenable
    ENV["CONFIRM"] = confirm
    capture_io { task.invoke }.first
  ensure
    ENV.delete("CONFIRM")
  end

  test "simulation : liste les cotisations à corriger, n'écrit rien" do
    output = run_task
    assert_match(/#{@stripe.piece_reference}.*contribution 0,00 € → 60,00 €/, output)
    assert_match(/2 cotisation\(s\) à corriger/, output)
    assert_equal 0, @stripe.reload.contribution_cents
  end

  test "écriture : 100 % au fonctionnement, journalisé, formations intactes, second passage vide" do
    run_task(confirm: "oui-contribuer")
    assert_equal [ 6000, 6000, 6000 ], [ @stripe, @manually, @already ].map { |r| r.reload.contribution_cents }
    assert_equal 0, @training.reload.contribution_cents
    assert @stripe.journal_events.any? { |e| e.action == "updated" }
    assert_match(/0 cotisation\(s\) à corriger/, run_task)
  end
end
