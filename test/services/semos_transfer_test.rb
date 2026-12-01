require "test_helper"

# Les transferts entre membres (epic #826, D17 b, D18, P33, P34, P37, ISC-1609) :
# payer un autre membre en Semos pour un service. Immédiat et définitif, au
# plancher du registre, avec un objet obligatoire, et la personne qui reçoit
# est prévenue.
class SemosTransferTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    travel_to Time.zone.local(2026, 10, 20, 12, 0)
    @hub = hubs(:wallonie)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(@hub)
    @lou = members(:one_member)
    @lea = members(:two_member)
    @lou_wallet = Semos::Wallet.activate!(@lou, accepted_version: SemosCharter::VERSION) # +5
    @lea_wallet = Semos::Wallet.activate!(@lea, accepted_version: SemosCharter::VERSION) # +5
    @lea.update!(visible_in_directory: true)
  end

  teardown { travel_back }

  def pay(amount = "2,5", memo: "Greffe de trois pommiers", from: @lou, to: @lea)
    Semos::Transfer.transfer!(from: from, to: to, amount: amount, memo: memo)
  end

  test "un transfert débite l'un, crédite l'autre, dit pour quoi et prévient la personne qui reçoit" do
    entry = nil
    assert_enqueued_emails(1) { entry = pay }

    assert_equal [ "transfer", 250, "Greffe de trois pommiers" ], [ entry.kind, entry.amount_cents, entry.memo ]
    assert_equal 500 - 250, @lou_wallet.balance_cents
    assert_equal 500 + 250, @lea_wallet.balance_cents
    assert Semos::Ledger.verify_chain.ok?

    assert_equal "à Two · Greffe de trois pommiers", Semos::Wallet.statement(@lou_wallet).first.detail
    assert_equal "de One · Greffe de trois pommiers", Semos::Wallet.statement(@lea_wallet).first.detail

    mail = MySemistoMailer.semos_received(entry_id: entry.id, from_name: "One", member: @lea)
    assert_equal [ "two@example.com" ], mail.to
    assert_equal "One t'a envoyé 2,5 Semos", mail.subject
    assert_match "Pour\u00A0: Greffe de trois pommiers", mail.text_part.body.to_s
  end

  test "le plancher du registre borne l'envoi ; un portefeuille gelé n'envoie pas" do
    pay("10") # 5 − 10 = −5 : le plancher, atteint
    assert_raises(Semos::Ledger::FloorReached) { pay("0,01") }
    assert_equal(-500, @lou_wallet.balance_cents)

    @lea_wallet.freeze_wallet!
    assert_raises(Semos::Ledger::Refused) { pay("1", from: @lea, to: @lou) }
  end

  test "montant, objet, destinataire : ce qui n'est pas clair est refusé, et rien ne part" do
    [ "0", "-2", "abc", "1,234", "" ].each do |bad|
      assert_raises(Semos::Transfer::Refused, bad) { pay(bad) }
    end
    assert_raises(Semos::Transfer::Refused) { pay("1", memo: "   ") }
    assert_raises(Semos::Transfer::Refused) { pay("1", memo: "x" * 141) }
    assert_raises(Semos::Transfer::Refused) { pay("1", to: @lou) }
    assert_raises(Semos::Transfer::Refused) { pay("1", to: nil) }
    @lea_wallet.freeze_wallet!
    assert_raises(Semos::Transfer::Refused) { pay("1") } # un destinataire gelé ne reçoit pas
    assert_equal 0, SemosEntry.where(kind: "transfer").count
  end

  test "pas de transfert vers un autre hub" do
    other = Hub.create!(name: "Les 4 Sources", slug: "quatre-sources")
    other.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 10, 1)))
    SemosAccount.ensure_for!(other)
    @lea_wallet.update_columns(hub_id: other.id)
    assert_raises(Semos::Transfer::Refused) { pay("1") }
  end

  test "on choisit parmi les membres de l'annuaire au portefeuille actif, soi-même exclu" do
    assert_equal [ @lea ], Semos::Transfer.recipients_for(@lou).to_a
    @lou.update!(visible_in_directory: true)
    assert_equal [ @lou ], Semos::Transfer.recipients_for(@lea).to_a
    @lea.update!(visible_in_directory: false)
    assert_empty Semos::Transfer.recipients_for(@lou)
    assert_not Semos::Transfer.recipient?(@lou, @lea)
  end

  test "les montants se lisent à la française, au centième" do
    assert_equal [ 200, 150, 25, nil, nil ], [ "2", "1,5", "0.25", "1,555", "1e3" ].map { Semos::Transfer.parse_amount(_1) }
  end
end
