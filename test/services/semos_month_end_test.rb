require "test_helper"

# La fin de mois des Semos (epic #826 phase 6, D4, D14, D27, ISC-1605) : la
# fonte des soldes positifs, la destruction des Semos honorés par les pôles.
# Ce qui est éprouvé avant tout : un compte ne fond qu'une fois par mois, sur
# son solde de minuit le dernier jour, et la fonte se lit dans l'historique.
class SemosMonthEndTest < ActiveSupport::TestCase
  OPENED_ON = Date.new(2026, 10, 1)

  setup do
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @hub = hubs(:wallonie)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: OPENED_ON))
    SemosAccount.ensure_for!(@hub)
    @emission = SemosAccount.system!(@hub, :emission)
    @burn = SemosAccount.system!(@hub, :burn)
    @wallet = Semos::Wallet.activate!(members(:one_member), accepted_version: SemosCharter::VERSION)
    Semos::Ledger.post!(debit: @emission, credit: @wallet, amount_cents: 1_500, kind: "volunteer_grant")
  end

  teardown { travel_back }

  def first_of_november! = travel_to(Time.zone.local(2026, 11, 1, 3, 30))
  def run! = Semos::MonthEnd.run!(on: Date.current)

  test "le 1er, un solde positif perd 3 % de ce qu'il était à minuit, ligne visible dans l'historique" do
    first_of_november!
    result = run!

    assert_equal 1, result.melted
    assert_equal 2_000 - 60, @wallet.balance_cents # 20 Semos − 3 % = 19,4
    entry = SemosEntry.find_by(kind: "demurrage")
    assert_equal @burn, entry.credit_account
    assert_equal "#{Semos.percent(300)} de ton solde de 20 Semos au 31 octobre", entry.memo
    assert_includes Semos::Wallet.statement(@wallet).map { _1.entry.kind }, "demurrage"
    assert Semos::Ledger.verify_chain.ok?
  end

  test "rejouer la nuit, ou passer chaque nuit du mois, ne fond qu'une fois" do
    first_of_november!
    run!
    travel_to Time.zone.local(2026, 11, 2, 3, 30)
    assert_no_difference -> { SemosEntry.count } do
      assert_equal Semos::MonthEnd::Result.empty, run!
    end
  end

  test "une fonte contre-passée par un humain n'est pas refaite la nuit suivante" do
    first_of_november!
    run!
    Semos::Ledger.reverse!(SemosEntry.find_by(kind: "demurrage"), memo: "Erreur")
    assert_equal 0, run!.melted
    assert_equal 2_000, @wallet.balance_cents
  end

  test "les crédits datés du 1er ne fondent pas ce mois-ci, quel que soit l'ordre des jobs" do
    first_of_november!
    Semos::Ledger.post!(debit: @emission, credit: @wallet, amount_cents: 1_000, kind: "volunteer_grant")
    run!
    assert_equal 60, SemosEntry.find_by(kind: "demurrage").amount_cents
  end

  test "un solde nul ou négatif ne fond pas" do
    other = Semos::Wallet.activate!(members(:two_member), accepted_version: SemosCharter::VERSION)
    Semos::Ledger.post!(debit: other, credit: @wallet, amount_cents: 1_000, kind: "transfer") # 5 − 10 = −5
    first_of_november!
    assert_equal 1, run!.melted
    assert_equal 0, SemosEntry.where(kind: "demurrage", debit_account: other).count
  end

  test "pas de fonte pour un mois d'avant l'ouverture" do
    travel_to Time.zone.local(2026, 10, 2, 3, 30) # fin de septembre : les Semos n'étaient pas ouverts
    assert_equal Semos::MonthEnd::Result.empty, run!
  end

  test "une nuit manquée est rattrapée la suivante" do
    travel_to Time.zone.local(2026, 11, 3, 3, 30)
    assert_equal 1, run!.melted
  end

  test "ce qu'un pôle a encaissé est détruit en entier à la fin du mois" do
    pole = @hub.poles.find_by(canonical_key: "nursery") || @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    pole_wallet = SemosAccount.for_pole!(pole)
    Semos::Ledger.post!(debit: @wallet, credit: pole_wallet, amount_cents: 300, kind: "purchase")
    first_of_november!
    result = run!

    assert_equal 1, result.burned
    assert_equal 0, pole_wallet.balance_cents
    assert_equal "Semos encaissés jusqu'au 31 octobre : 3 Semos détruits", SemosEntry.find_by(kind: "pole_burn").memo
  end

  test "la prochaine fonte estimée, pour Mes Semos" do
    estimate = Semos::MonthEnd.next_demurrage(@wallet)
    assert_equal Date.new(2026, 11, 1), estimate.on
    assert_equal 60, estimate.amount_cents
  end

  test "le job passe chaque nuit" do
    config = YAML.safe_load_file(Rails.root.join("config/recurring.yml"), aliases: true)
    %w[production development].each do |env|
      assert_equal "SemosMonthEndJob", config.dig(env, "semos_month_end", "class")
    end
    first_of_november!
    assert_equal 1, SemosMonthEndJob.perform_now.melted
  end
end
