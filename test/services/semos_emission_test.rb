require "test_helper"

# L'émission nocturne des Semos (epic #826 phase 4, D7, D37, ISC-1603) : une
# heure pointée en « Semos » devient 1 Semos sur le portefeuille de qui l'a
# donnée. C'est de la monnaie : ce qui est éprouvé ici avant tout, c'est
# qu'une heure n'est JAMAIS créditée deux fois, et qu'une correction du
# pointage se lit dans le registre au lieu de le réécrire.
class SemosEmissionTest < ActiveSupport::TestCase
  OPENED_ON = Date.new(2026, 10, 1)

  setup do
    travel_to Time.zone.local(2026, 10, 16, 3, 0)
    @hub = hubs(:wallonie)
    @hub.ensure_default_structure!
    @user = users(:one)
    @member = members(:one_member)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: OPENED_ON))
    SemosAccount.ensure_for!(@hub)
    @wallet = Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION)
    @project = Project.create!(hub: @hub, name: "Jardin de l'école", kind: "circle", creator: @user, time_tracking_enabled: true)
  end

  teardown { travel_back }

  def sheet(hours: 2, billable: false, worked_on: Date.new(2026, 10, 14), user: @user, project: @project)
    Recording.compose!(bucket: project, creator: user, parent: nil,
                       recordable: Timesheet.new(user: user, hours: hours, billable: billable, worked_on: worked_on),
                       title: "temps").recordable
  end

  def run! = Semos::Emission.run!(on: Date.current)

  def grants = SemosEntry.where(kind: "volunteer_grant")

  test "une heure « Semos » devient 1 Semos, avec le projet et la date dans l'historique" do
    s = sheet(hours: 2.5)
    result = run!

    assert_equal 1, result.granted
    assert_equal 500 + 250, @wallet.balance_cents
    grant = grants.sole
    assert_equal s, grant.source
    assert_equal "Jardin de l'école · 2,5 h données le 14 octobre", grant.memo
    assert_equal Date.current, grant.occurred_on
    assert Semos::Ledger.verify_chain.ok?
  end

  test "rejouer la nuit ne crédite rien de plus" do
    sheet
    run!
    assert_no_difference -> { SemosEntry.count } do
      result = run!
      assert_equal Semos::Emission::Result.empty, result
    end
  end

  test "une heure facturable, d'avant l'ouverture ou datée de demain n'émet pas" do
    sheet(billable: true)
    sheet(worked_on: OPENED_ON - 1)
    sheet(worked_on: Date.current + 1)
    assert_equal 0, run!.granted
  end

  test "une heure donnée dans un hub sans Semos n'émet pas ici" do
    other_hub = Hub.create!(name: "Les 4 Sources", slug: "quatre-sources")
    other_hub.ensure_default_structure!
    elsewhere = Project.create!(hub: other_hub, name: "Potager", kind: "circle", creator: @user, time_tracking_enabled: true)
    sheet(project: elsewhere)
    assert_equal 0, run!.granted
  end

  test "sans portefeuille, les heures attendent ; elles arrivent la nuit qui suit l'activation" do
    other = users(:two)
    sheet(user: other)
    assert_equal 0, run!.granted

    wallet = Semos::Wallet.activate!(members(:two_member), accepted_version: SemosCharter::VERSION)
    assert_equal 200, Semos::Emission.pending_for(wallet)
    assert_equal 1, run!.granted
    assert_equal 500 + 200, wallet.balance_cents
  end

  test "corriger une ligne créditée : contre-passation visible, puis le bon montant" do
    s = sheet(hours: 2)
    run!
    s.corriger(hours: 3)

    assert_equal 100, Semos::Emission.pending_for(@wallet)
    result = run!
    assert_equal 1, result.corrected
    assert_equal 500 + 300, @wallet.balance_cents
    assert_equal 2, grants.count
    reversal = SemosEntry.find_by(kind: "reversal")
    assert_equal grants.order(:sequence).first, reversal.reversed_entry
    assert_match "Crédit retiré", reversal.memo
    assert_equal Semos::Emission::Result.empty, run!
  end

  test "repasser en facturable ou jeter à la corbeille retire le crédit" do
    billed = sheet(hours: 1)
    trashed = sheet(hours: 2)
    run!
    billed.update!(billable: true)
    trashed.recording.trash!

    result = run!
    assert_equal 2, result.withdrawn
    assert_equal 500, @wallet.balance_cents
    assert Semos::Ledger.verify_chain.ok?
  end

  test "un portefeuille gelé ne reçoit pas de nouvelles heures" do
    sheet
    @wallet.freeze_wallet!
    assert_equal 0, run!.granted
    assert_equal 0, Semos::Emission.pending_for(@wallet)
  end

  test "le job tourne chaque nuit" do
    config = YAML.safe_load_file(Rails.root.join("config/recurring.yml"), aliases: true)
    %w[production development].each do |env|
      assert_equal "SemosEmissionJob", config.dig(env, "semos_emission", "class")
    end
    sheet
    assert_equal 1, SemosEmissionJob.perform_now.granted
  end
end
