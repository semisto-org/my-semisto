require "test_helper"
require "rake"

# 2026-10-07 — `academio:prix_de_base` reprend le prix saisi sur le PROJET (que
# rien ne facturait) dans le tarif de base, là seulement où celui-ci manque ou est
# à 0 €. Un tarif déjà chiffré fait foi et n'est jamais écrasé.
class AcademioPrixDeBaseTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    Rails.application.load_tasks unless Rake::Task.task_defined?("academio:prix_de_base")
  end

  def formation(name, price_cents:, deposit_cents: 0)
    Project.create!(hub: hubs(:wallonie), name: name, kind: "academy", creator: @user,
                    price_cents: price_cents, deposit_cents: deposit_cents)
  end

  def run_task(confirm: nil)
    task = Rake::Task["academio:prix_de_base"]
    task.reenable
    ENV["CONFIRM"] = confirm
    capture_io { task.invoke }.first
  ensure
    ENV.delete("CONFIRM")
  end

  test "simulation : liste, n'écrit rien" do
    without_rate = formation("Taille douce", price_cents: 9_500)

    output = run_task

    assert_match(/À RECOPIER/, output)
    assert_nil without_rate.reload.base_tariff
  end

  test "écriture : pose le tarif manquant, complète un tarif à 0 €, n'écrase jamais un tarif chiffré" do
    without_rate = formation("Taille douce", price_cents: 9_500, deposit_cents: 3_000)
    a_zero = formation("Greffe", price_cents: 6_000)
    list = a_zero.participant_list_root(creator: @user)
    zero = ParticipantCategory.add_to!(list, creator: @user, attributes: { label: "470", price_euros: "0" }).recordable
    figure = formation("Focus", price_cents: 1_000)
    yes = ParticipantCategory.add_to!(figure.participant_list_root(creator: @user), creator: @user,
                                       attributes: { label: "Participation", price_euros: "980" }).recordable

    run_task(confirm: "oui-copier")

    base = without_rate.reload.base_tariff
    assert_equal [ 9_500, 3_000 ], [ base.price_cents, base.deposit_cents ]
    assert_equal 6_000, zero.reload.price_cents
    assert_equal "470", zero.label, "l'intitulé existant ne bouge pas"
    assert_equal 98_000, yes.reload.price_cents, "un tarif chiffré fait foi"
  end
end
