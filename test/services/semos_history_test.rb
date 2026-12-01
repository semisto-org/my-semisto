require "test_helper"

# L'historique reconnu (epic #826 phase 8, D28, D35, D40, P10, P16, ISC-1608) :
# les heures « Semos » d'avant l'ouverture valent 1 Semos chacune, créditées un
# peu chaque mois pendant l'étalement. Ce qui est éprouvé avant tout : aucune
# heure n'est comptée deux fois (ni avec l'émission, ni d'un mois sur l'autre),
# le rattrapage tient les heures arrivées tard et les portefeuilles activés
# tard, et au bout de l'étalement chacun a reçu exactement son historique.
class SemosHistoryTest < ActiveSupport::TestCase
  OPENED_ON = Date.new(2026, 10, 16)

  setup do
    travel_to Time.zone.local(2026, 10, 20, 3, 20)
    @hub = hubs(:wallonie)
    @hub.ensure_default_structure!
    @user = users(:one)
    @member = members(:one_member)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: OPENED_ON))
    SemosAccount.ensure_for!(@hub)
    @wallet = Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION) # +5
    @project = Project.create!(hub: @hub, name: "Jardin de l'école", kind: "circle", creator: @user, time_tracking_enabled: true)
  end

  teardown { travel_back }

  def sheet(hours: 60, billable: false, worked_on: Date.new(2025, 6, 14), user: @user, project: @project)
    Recording.compose!(bucket: project, creator: user, parent: nil,
                       recordable: Timesheet.new(user: user, hours: hours, billable: billable, worked_on: worked_on),
                       title: "temps").recordable
  end

  def at(date) = travel_to(date.in_time_zone.change(hour: 3, min: 20))

  def run!(on = Date.current) = Semos::History.run!(on: on)

  def grants = SemosEntry.where(kind: "history_grant").order(:sequence)

  def history_cents(member = @member)
    SemosEntry.joins(:credit_account).where(kind: "history_grant", semos_accounts: { member_id: member.id })
              .where.missing(:reversal).sum(:amount_cents)
  end

  test "rien avant le premier mois ; le 1er novembre, un 120e de l'historique, daté du 1er et lisible" do
    sheet(hours: 60)
    sheet(hours: 60, worked_on: OPENED_ON - 1)
    assert_equal Semos::History::Result.empty, run!
    plan = Semos::History.plan_for(@wallet)
    assert_equal [ 12_000, 0, Date.new(2026, 11, 1), 100 ], [ plan.hours_cents, plan.granted_cents, plan.next_on, plan.next_cents ]

    at Date.new(2026, 11, 1)
    assert_equal 1, run!.granted
    grant = grants.sole
    assert_equal [ 100, Date.new(2026, 11, 1), "member" ], [ grant.amount_cents, grant.occurred_on, grant.credit_account.kind ]
    assert_equal "Mois 1 sur 120 · tes 120 h données jusqu'au 15 octobre 2026", grant.memo
    assert_equal 500 + 100, @wallet.balance_cents
    assert Semos::Ledger.verify_chain.ok?

    plan = Semos::History.plan_for(@wallet)
    assert_equal [ 1, 100, Date.new(2026, 12, 1), 100 ], [ plan.months_elapsed, plan.granted_cents, plan.next_on, plan.next_cents ]
  end

  test "rejouer la nuit, ou une autre nuit du même mois, ne crédite rien de plus" do
    sheet(hours: 120)
    at Date.new(2026, 11, 1)
    run!
    assert_no_difference -> { SemosEntry.count } do
      run!
      at Date.new(2026, 11, 17)
      assert_equal Semos::History::Result.empty, run!
    end
  end

  test "une seule date de coupure : la veille de l'ouverture est de l'historique, le jour d'ouverture est de l'émission" do
    sheet(hours: 120, worked_on: OPENED_ON - 1)
    sheet(hours: 8, worked_on: OPENED_ON)
    sheet(hours: 50, billable: true)
    other_hub = Hub.create!(name: "Les 4 Sources", slug: "quatre-sources")
    other_hub.ensure_default_structure!
    sheet(hours: 40, project: Project.create!(hub: other_hub, name: "Potager", kind: "circle", creator: @user, time_tracking_enabled: true))
    trashed = sheet(hours: 30)
    trashed.recording.trash!

    assert_equal 12_000, Semos::History.plan_for(@wallet).hours_cents
    assert_equal 1, Semos::Emission.run!(on: Date.current).granted
    assert_equal 800, SemosEntry.where(kind: "volunteer_grant").sum(:amount_cents) # le jour d'ouverture, une fois
  end

  test "des heures d'avant qui arrivent tard (dernier import Notion) : le mois suivant rattrape leur part" do
    sheet(hours: 120)
    at Date.new(2026, 11, 1)
    run!
    sheet(hours: 120, worked_on: Date.new(2026, 3, 2)) # importé en novembre

    at Date.new(2026, 12, 1)
    assert_equal 1, run!.granted
    assert_equal 300, grants.last.amount_cents # dû 240 h × 2/120 = 4, déjà reçu 1
    assert_equal 400, history_cents
  end

  test "un portefeuille activé en cours de route reçoit les mois écoulés la nuit suivante, puis un mois à la fois" do
    two = members(:two_member)
    sheet(hours: 240, user: users(:two))
    at Date.new(2027, 3, 10)
    assert_equal 0, run!.granted # pas de portefeuille : rien ne part

    wallet = Semos::Wallet.activate!(two, accepted_version: SemosCharter::VERSION)
    assert_equal [ Date.new(2027, 3, 11), 1_000 ], Semos::History.plan_for(wallet).then { [ _1.next_on, _1.next_cents ] }
    at Date.new(2027, 3, 11)
    assert_equal 1, run!.granted
    assert_equal 1_000, history_cents(two) # novembre → mars : 5 mois × 2 Semos

    at Date.new(2027, 4, 1)
    run!
    assert_equal 1_200, history_cents(two)
  end

  test "un portefeuille gelé ne reçoit pas, et rattrape à son dégel" do
    sheet(hours: 120)
    @wallet.freeze_wallet!
    at Date.new(2026, 11, 1)
    assert_equal 0, run!.granted
    assert_nil Semos::History.plan_for(@wallet).next_on # gelé : pas de prochain crédit annoncé
    at Date.new(2026, 12, 1)
    run!
    assert_equal 0, history_cents

    @wallet.unfreeze_wallet!
    at Date.new(2026, 12, 2)
    run!
    assert_equal 200, history_cents
  end

  test "une heure d'historique retirée du pointage n'est jamais reprise : les crédits attendent que le dû rattrape" do
    keep = sheet(hours: 120)
    removed = sheet(hours: 120)
    at Date.new(2027, 1, 1)
    run!
    assert_equal 600, history_cents # 240 h × 3/120

    removed.recording.trash!
    at Date.new(2027, 2, 1)
    assert_equal 0, run!.granted # dû 120 h × 4/120 = 4 < 6 déjà reçus
    assert_equal 600, history_cents
    assert keep

    at Date.new(2027, 7, 1)
    run!
    assert_equal 900, history_cents # dû 120 × 9/120 = 9
  end

  test "au bout de l'étalement, chacun a reçu exactement son historique, arrondis compris" do
    sheet(hours: 7.25)
    at Date.new(2031, 10, 1) # mois 60
    run!
    assert_equal 363, history_cents # 725 × 60/120 = 362,5 → 363

    at Date.new(2036, 10, 1) # mois 120
    run!
    assert_equal 725, history_cents
    at Date.new(2037, 3, 1)
    assert_equal 0, run!.granted
    assert_nil Semos::History.plan_for(@wallet).next_on
  end

  test "un crédit du 1er ne fond pas le mois même : la fonte porte sur le solde de la veille" do
    10.times { sheet(hours: 120) }
    at Date.new(2026, 11, 1)
    run!
    Semos::MonthEnd.run!(on: Date.current)
    melt = SemosEntry.find_by(kind: "demurrage")
    assert_equal 15, melt.amount_cents # 3 % des 5 Semos du 31 octobre, pas des 15 du 1er
  end

  test "le pilotage voit les totaux, portefeuille ouvert ou non" do
    sheet(hours: 120)
    sheet(hours: 36, user: users(:two))
    at Date.new(2026, 11, 1)
    run!
    summary = Semos::History.new(@hub).summary
    assert_equal [ 15_600, 2, 1, 100, 130 ],
                 [ summary.hours_cents, summary.people, summary.with_wallet, summary.granted_cents, summary.monthly_cents ]
    assert_equal [ users(:one), users(:two) ], Semos::History.new(@hub).people.map(&:user)
  end

  test "le job passe chaque nuit, entre les crédits du jour et la fonte" do
    config = YAML.safe_load_file(Rails.root.join("config/recurring.yml"), aliases: true)
    %w[production development].each do |env|
      assert_equal "SemosHistoryJob", config.dig(env, "semos_history", "class")
      assert_equal "every day at 3:20am Europe/Brussels", config.dig(env, "semos_history", "schedule")
    end
    sheet(hours: 120)
    at Date.new(2026, 11, 1)
    assert_equal 1, SemosHistoryJob.perform_now.granted
  end
end
