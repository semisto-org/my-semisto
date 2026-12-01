require "test_helper"

# Semos phase 3 (epic #826, ISC-212, ISC-1601) — activer son portefeuille, c'est
# accepter la charte : un seul portefeuille, un seul crédit d'activation, et la
# preuve du texte exact accepté.
class SemosWalletTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @member = members(:one_member)
    @policy = @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
  end

  def activate!(member = @member) = Semos::Wallet.activate!(member, accepted_version: SemosCharter::VERSION)

  test "sans règle en vigueur dans aucun de ses hubs, les Semos ne sont pas ouverts" do
    SemosPolicy.delete_all
    assert_nil Semos::Wallet.hub_for(@member)
    assert_raises(Semos::Wallet::NotOpen) { activate! }
    assert_equal 0, SemosAccount.count
  end

  test "le hub de domiciliation est le plus ancien hub d'adhésion où les Semos sont ouverts" do
    assert_equal @hub, Semos::Wallet.hub_for(@member)
    catalunya = hubs(:catalunya)
    SemosPolicy.delete_all
    catalunya.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
    assert_equal catalunya, Semos::Wallet.hub_for(@member), "seul hub ouvert"
  end

  test "activer ouvre le portefeuille, enregistre l'accord et verse le crédit d'activation" do
    wallet = activate!

    assert wallet.member_wallet?
    assert_equal @hub, wallet.hub
    assert wallet.activated_at.present?
    assert_equal 500, wallet.balance_cents

    acceptance = SemosCharterAcceptance.sole
    assert_equal SemosCharter::VERSION, acceptance.version
    assert_includes acceptance.body, "Chaque membre reçoit 5 Semos à l'activation"
    assert_includes acceptance.body, "un solde positif perd 3 %"
    assert_includes acceptance.body, "jusqu'à −5 Semos"
    assert_includes acceptance.body, "étalé sur 10 ans"
    assert_equal Digest::SHA256.hexdigest(acceptance.body), acceptance.body_digest

    grant = wallet.entries.sole
    assert_equal "initial_grant", grant.kind
    assert_equal acceptance, grant.source
    assert Semos::Ledger.verify_chain.ok?
  end

  test "l'accord garde les valeurs de la règle du jour, pas celles d'après" do
    SemosPolicy.where(id: @policy.id).update_all(initial_credit_cents: 300) # règle en vigueur : hors modèle
    activate!
    assert_includes SemosCharterAcceptance.sole.body, "Chaque membre reçoit 3 Semos"
  end

  test "on n'active pas deux fois" do
    activate!
    assert_raises(Semos::Wallet::AlreadyActive) { activate! }
    assert_equal 1, SemosAccount.wallets.count
    assert_equal 1, SemosEntry.count
  end

  test "une version de charte autre que la version en cours est refusée" do
    assert_raises(Semos::Wallet::CharterNotAccepted) do
      Semos::Wallet.activate!(@member, accepted_version: SemosCharter::VERSION + 1)
    end
    assert_raises(Semos::Wallet::CharterNotAccepted) { Semos::Wallet.activate!(@member, accepted_version: nil) }
    assert_equal 0, SemosAccount.count
  end

  test "un membre qui revient après une clôture ne reçoit pas un second crédit d'activation" do
    first = activate!
    first.update_columns(status: "closed", closed_at: Time.current)
    SemosCharterAcceptance.where(member: @member).delete_all

    second = activate!
    refute_equal first, second
    assert_equal 0, second.balance_cents
  end

  test "un crédit d'activation à zéro ne pose aucune écriture" do
    SemosPolicy.where(id: @policy.id).update_all(initial_credit_cents: 0)
    wallet = activate!
    assert_equal 0, SemosEntry.count
    assert_equal 0, wallet.balance_cents
  end

  test "l'accord est immuable" do
    activate!
    acceptance = SemosCharterAcceptance.sole
    assert_raises(ActiveRecord::ReadOnlyRecord) { acceptance.update!(version: 9) }
    refute acceptance.destroy
    assert SemosCharterAcceptance.exists?(acceptance.id)
  end

  test "une nouvelle version de la charte se ré-accepte, une fois" do
    activate!
    refute Semos::Wallet.needs_acceptance?(@member)

    stub_const(SemosCharter, :VERSION, SemosCharter::VERSION + 1) do
      assert Semos::Wallet.needs_acceptance?(@member)
      Semos::Wallet.accept_charter!(@member, accepted_version: SemosCharter::VERSION)
      Semos::Wallet.accept_charter!(@member, accepted_version: SemosCharter::VERSION)
      refute Semos::Wallet.needs_acceptance?(@member)
      assert_equal [ 1, 2 ], SemosCharterAcceptance.where(member: @member).order(:version).pluck(:version)
    end
    assert_equal 1, SemosEntry.count, "ré-accepter ne recrédite rien"
  end

  test "ré-accepter sans portefeuille est refusé" do
    assert_raises(Semos::Wallet::NotOpen) { Semos::Wallet.accept_charter!(@member, accepted_version: SemosCharter::VERSION) }
  end

  test "l'historique va du plus récent au plus ancien, signé, avec le solde après chaque mouvement" do
    wallet = activate!
    other = Semos::Wallet.activate!(members(:two_member), accepted_version: SemosCharter::VERSION)
    Semos::Ledger.post!(debit: wallet, credit: other, amount_cents: 200, kind: "transfer")
    Semos::Ledger.post!(debit: other, credit: wallet, amount_cents: 50, kind: "transfer", memo: "Greffe de pommiers")

    lines = Semos::Wallet.statement(wallet)
    assert_equal [ 50, -200, 500 ], lines.map(&:amount_cents)
    assert_equal [ 350, 300, 500 ], lines.map(&:balance_cents)
    assert_equal "de #{members(:two_member).name} · Greffe de pommiers", lines[0].detail
    assert_equal "à #{members(:two_member).name}", lines[1].detail
    assert_nil lines[2].detail, "le crédit d'activation vient de l'émission, qu'on ne nomme pas"
    assert_equal "Crédit d'activation", lines[2].label
  end

  test "affichage des montants" do
    assert_equal "5", Semos.amount(500)
    assert_equal "0,5", Semos.amount(50)
    assert_equal "−5", Semos.amount(-500)
    assert_equal "+2,25", Semos.amount(225, signed: true)
    assert_equal "1 200", Semos.amount(120_000)
    assert_equal "3 %", Semos.percent(300)
    assert_equal "2,5 %", Semos.percent(250)
  end

  private

  def stub_const(klass, name, value)
    old = klass.const_get(name)
    klass.send(:remove_const, name)
    klass.const_set(name, value)
    yield
  ensure
    klass.send(:remove_const, name)
    klass.const_set(name, old)
  end
end
