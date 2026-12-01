require "test_helper"

# Le contrôle nocturne des Semos (epic #826, D7, P55, ISC-1610) : trois règles
# fixes relisent, avant l'émission, les heures qu'elle s'apprête à créditer. Ce
# qui est éprouvé ici : une ligne retenue n'est PAS créditée, rien de déjà
# crédité n'est repris, la personne et le pilotage sont prévenus, et une
# personne qui corrige son pointage est libérée sans que personne n'intervienne.
class SemosControlTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper
  include FinancioTestHelper

  OPENED_ON = Date.new(2026, 10, 1)

  setup do
    travel_to Time.zone.local(2026, 10, 16, 2, 50)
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

  def sheet(hours: 2, billable: false, worked_on: Date.new(2026, 10, 14), user: @user, project: @project, description: nil)
    Recording.compose!(bucket: project, creator: user, parent: nil,
                       recordable: Timesheet.new(user: user, hours: hours, billable: billable, worked_on: worked_on, description: description),
                       title: "temps").recordable
  end

  def control! = Semos::Control.run!(on: Date.current)
  def emit! = Semos::Emission.run!(on: Date.current)
  def night! = [ control!, emit! ]

  test "une journée raisonnable ne retient rien, et l'émission crédite" do
    sheet(hours: 6)
    sheet(hours: 4, billable: true)
    control_result, emission = night!
    assert_equal 0, control_result.flagged
    assert_equal 1, emission.granted
    assert_empty SemosFlag.all
  end

  test "plus de 12 h dans la journée : la ligne est retenue, la personne et le pilotage prévenus, rien n'est crédité" do
    financio_grant!(users(:two))
    sheet(hours: 6, billable: true)
    s = sheet(hours: 8)
    control_result = nil
    assert_enqueued_emails 2 do
      control_result = control!
    end
    assert_equal 1, control_result.flagged
    flag = SemosFlag.sole
    assert_equal [ "day_total", "pending", s.id, @user.id ], [ flag.kind, flag.status, flag.timesheet_id, flag.user_id ]
    assert_equal "14 h pointées le 14 octobre 2026, au-delà de 12 h dans une journée.", flag.reason
    assert_equal "Jardin de l'école · 14 octobre 2026 · 8 h", flag.line_label

    assert_equal 0, emit!.granted
    assert_equal 500, @wallet.balance_cents
    assert_equal 0, Semos::Emission.pending_for(@wallet)
    assert_equal 800, Semos::Emission.held_for(@wallet)
  end

  test "plus de 60 h dans la semaine, tous projets confondus" do
    other = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @user, time_tracking_enabled: true)
    (12..16).each { |day| sheet(hours: 10, billable: true, worked_on: Date.new(2026, 10, day), project: other) }
    s = sheet(hours: 11, worked_on: Date.new(2026, 10, 13))
    control!
    flag = SemosFlag.find_by!(kind: "week_total")
    assert_equal s.id, flag.timesheet_id
    assert_match "61 h pointées la semaine du 12 octobre 2026", flag.reason
  end

  test "la même ligne deux fois : la première passe, la seconde attend" do
    first = sheet(hours: 3, description: "Taille")
    second = sheet(hours: 3, description: "taille ")
    control!
    flag = SemosFlag.sole
    assert_equal [ "duplicate", second.id ], [ flag.kind, flag.timesheet_id ]
    assert_equal 1, emit!.granted
    assert_equal first, SemosEntry.find_by!(kind: "volunteer_grant").source
  end

  test "la personne corrige son pointage : la nuit suivante lève le signalement et crédite" do
    s = sheet(hours: 14)
    control!
    assert_equal 0, emit!.granted

    s.update!(hours: 9)
    control_result, emission = night!
    assert_equal 1, control_result.lifted
    assert_equal "lifted", SemosFlag.sole.status
    assert_equal 1, emission.granted
    assert_equal 500 + 900, @wallet.balance_cents
  end

  test "une ligne mise à la corbeille lève son signalement" do
    s = sheet(hours: 14)
    control!
    s.recording.trash!
    assert_equal 1, control!.lifted
  end

  test "validée : créditée la nuit suivante, plus jamais retenue à l'identique ; si elle grossit, elle revient" do
    s = sheet(hours: 13)
    control!
    SemosFlag.sole.clear!(by: users(:two))
    control_result, emission = night!
    assert_equal 0, control_result.flagged
    assert_equal 1, emission.granted
    assert_equal 500 + 1300, @wallet.balance_cents

    s.update!(hours: 16)
    assert_equal 1, control!.flagged
    assert_equal "pending", SemosFlag.sole.status
    emission = emit!
    assert_equal 0, emission.granted + emission.corrected + emission.withdrawn
    assert_equal 500 + 1300, @wallet.balance_cents, "le crédit déjà parti n'est jamais repris (D7)"
  end

  test "écartée : jamais créditée telle quelle, et la nuit ne la rouvre pas" do
    sheet(hours: 13)
    control!
    SemosFlag.sole.reject!(by: users(:two), note: "On en parle ?")
    _, emission = night!
    assert_equal 0, emission.granted
    assert_equal "rejected", SemosFlag.sole.status
    assert_equal 0, Semos::Emission.held_for(@wallet), "rien n'attend plus de relecture"
  end

  test "une ligne déjà créditée n'est jamais relue, même si la journée déborde ensuite" do
    sheet(hours: 8)
    night!
    sheet(hours: 8, billable: true)
    assert_equal 0, control!.flagged
    assert_empty SemosFlag.all
  end

  test "rejouer la nuit ne signale ni ne prévient deux fois" do
    sheet(hours: 14)
    control!
    assert_no_enqueued_emails do
      assert_equal 0, control!.flagged
    end
    assert_equal 1, SemosFlag.count
  end

  test "la chaîne rompue : une alerte au pilotage, levée quand la chaîne se vérifie à nouveau" do
    financio_grant!(users(:two))
    broken = Semos::Ledger::VerifyResult.new(ok: false, checked: 3, broken_at: 2, reason: "hash")
    night = -> { Semos::Control.new(@hub, on: Date.current, chain: broken).run! }
    assert_enqueued_emails 1 do
      refute night.call.chain_ok
    end
    assert_no_enqueued_emails { night.call }
    alert = SemosFlag.sole
    assert alert.chain?
    assert_match "à partir de l'écriture n° 2", alert.reason

    control!
    assert_equal "lifted", alert.reload.status
  end

  test "un autre hub sans Semos n'est pas contrôlé" do
    other_hub = Hub.create!(name: "Les 4 Sources", slug: "quatre-sources")
    other_hub.ensure_default_structure!
    elsewhere = Project.create!(hub: other_hub, name: "Potager", kind: "circle", creator: @user, time_tracking_enabled: true)
    sheet(hours: 20, project: elsewhere)
    control!
    assert_empty SemosFlag.all
  end
end
