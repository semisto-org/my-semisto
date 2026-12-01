require "test_helper"

# Semos × fusion de doublons (D12/P57 du plan, epic #826) : deux comptes en
# double fusionnent sans qu'une seule écriture du registre soit réécrite.
class SemosMergeTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
    @emission = SemosAccount.system!(@hub, :emission)

    @survivor = User.create!(email_address: "gagnant-semos@example.com", password: "password", full_name: "Lou G.")
    @absorbed = User.create!(email_address: "perdant-semos@example.com", password: "password", full_name: "Lou P.")
    Membership.create!(user: @survivor, hub: @hub, role: "member")
    Membership.create!(user: @absorbed, hub: @hub, role: "member")
    [ @survivor, @absorbed ].each do |user|
      next if user.reload.member
      user.update!(member: Member.create!(email: user.email_address, name: user.full_name, locale: "fr"))
    end
  end

  def wallet!(user, cents)
    account = SemosAccount.create!(hub: @hub, kind: "member", member: user.reload.member)
    Semos::Ledger.post!(debit: @emission, credit: account, amount_cents: cents, kind: "volunteer_grant") if cents.positive?
    account
  end

  test "seul l'absorbé avait un portefeuille : il passe au survivant tel quel" do
    wallet = wallet!(@absorbed, 700)
    entries_before = SemosEntry.order(:sequence).pluck(:id, :entry_hash)

    @survivor.merge_into!(@absorbed, actor: @admin)

    assert_equal wallet, SemosAccount.wallet_of(@survivor.reload.member)
    assert_equal 700, wallet.reload.balance_cents
    assert_equal entries_before, SemosEntry.order(:sequence).pluck(:id, :entry_hash), "aucune écriture réécrite"
  end

  test "les deux avaient un portefeuille : le solde rejoint le survivant par une clôture, l'autre est clos" do
    keep = wallet!(@survivor, 300)
    gone = wallet!(@absorbed, 450)

    @survivor.merge_into!(@absorbed, actor: @admin)

    assert_equal keep, SemosAccount.wallet_of(@survivor.reload.member)
    assert_equal 750, keep.reload.balance_cents
    gone.reload
    assert gone.closed?
    assert_equal @survivor.member, gone.member, "le portefeuille clos reste rattaché au survivant, avec son historique"
    assert_equal 0, gone.balance_cents
    closing = keep.entries.last
    assert_equal "closing", closing.kind
    assert_equal @admin, closing.created_by
    assert Semos::Ledger.verify_chain.ok?
  end

  test "un solde négatif de l'absorbé est repris par le survivant" do
    keep = wallet!(@survivor, 300)
    gone = wallet!(@absorbed, 0)
    other = SemosAccount.create!(hub: @hub, kind: "member", member: members(:two_member))
    Semos::Ledger.post!(debit: gone, credit: other, amount_cents: 200, kind: "transfer")

    @survivor.merge_into!(@absorbed, actor: @admin)

    assert_equal 100, keep.reload.balance_cents
    assert_equal 0, gone.reload.balance_cents
  end

  test "les accords à la charte suivent le survivant, sans doublon de version" do
    Semos::Wallet.activate!(@survivor.reload.member, accepted_version: SemosCharter::VERSION)
    absorbed_member = @absorbed.reload.member
    Semos::Wallet.activate!(absorbed_member, accepted_version: SemosCharter::VERSION)

    @survivor.merge_into!(@absorbed, actor: @admin)

    assert_equal 1, SemosCharterAcceptance.where(member: @survivor.reload.member).count
    refute SemosCharterAcceptance.exists?(member_id: absorbed_member.id)
  end
end
