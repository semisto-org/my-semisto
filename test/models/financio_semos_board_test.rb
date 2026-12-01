require "test_helper"

# ISC-1606 — le tableau de bord des Semos (D39) : des totaux tirés du registre,
# où une contre-passation compte en moins dans la colonne qu'elle corrige.
class FinancioSemosBoardTest < ActiveSupport::TestCase
  setup do
    travel_to Time.zone.local(2026, 10, 15, 12, 0)
    @hub = hubs(:wallonie)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @emission = SemosAccount.system!(@hub, :emission)
    @pot = SemosAccount.system!(@hub, :community_pot)
    @wallet = Semos::Wallet.activate!(members(:one_member), accepted_version: SemosCharter::VERSION) # +5
    grant = Semos::Ledger.post!(debit: @emission, credit: @wallet, amount_cents: 2_000, kind: "volunteer_grant")
    Semos::Ledger.post!(debit: @emission, credit: @wallet, amount_cents: 300, kind: "volunteer_grant")
    Semos::Ledger.reverse!(grant, memo: "corrigé") # 20 retirés : reste 3 h
    Semos::Ledger.post!(debit: @emission, credit: @pot, amount_cents: 750, kind: "invoice_fee")
    pole = @hub.poles.find_by(canonical_key: "nursery") || @hub.poles.create!(label: "Pépinière-école", canonical_key: "nursery")
    @pole_wallet = SemosAccount.for_pole!(pole)
    Semos::Ledger.post!(debit: @wallet, credit: @pole_wallet, amount_cents: 400, kind: "purchase")
    travel_to Time.zone.local(2026, 11, 1, 3, 30)
    Semos::MonthEnd.run!
    travel_to Time.zone.local(2026, 11, 10, 12, 0)
    @board = Financio::SemosBoard.new(@hub)
  end

  teardown { travel_back }

  test "les mois depuis l'ouverture, du plus récent au plus ancien" do
    assert_equal [ Date.new(2026, 11, 1), Date.new(2026, 10, 1) ], @board.months.map(&:month)
  end

  test "octobre : créés par canal, contre-passation déduite, absorbés par pôle" do
    october = @board.months.last
    assert_equal({ "volunteer_grant" => 300, "initial_grant" => 500, "client_share" => 0, "invoice_fee" => 750, "history_grant" => 0 },
                 october.created_by_kind)
    assert_equal 1_550, october.created_cents
    assert_equal 400, october.absorbed_cents
    assert_in_delta 400.0 / 1_550, october.ratio
  end

  test "novembre : la fonte d'octobre et les Semos honorés par le pôle" do
    november = @board.months.first
    assert_equal 12, november.melted_cents # 3 % de 4 Semos
    assert_equal 400, november.honored_cents
    assert_equal 0, november.created_cents
  end

  test "masse en circulation, pot commun, plancher, chaîne" do
    assert_equal 400 - 12, @board.circulation_cents
    assert_equal 750, @board.pot_cents
    assert_equal 0, @board.at_floor
    assert @board.chain.ok?
    assert_equal 1, @board.active_wallets
    assert_equal 1, @board.poles.size
  end

  test "un hub sans Semos n'a pas de tableau" do
    other = Hub.create!(name: "Les 4 Sources", slug: "quatre-sources")
    refute Financio::SemosBoard.new(other).open?
    assert_empty Financio::SemosBoard.new(other).months
  end
end
