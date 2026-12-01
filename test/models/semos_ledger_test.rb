require "test_helper"

# LE REGISTRE SEMOS (epic #826, phase 2 — SEQUENCING 9.2) :
#   ISC-216 — toute écriture débite un compte et en crédite un autre, montant > 0 ;
#   ISC-217 — une écriture ne se modifie pas et ne s'efface pas, elle se contre-passe ;
#   ISC-218 — le plancher se vérifie sous verrou (le test de concurrence vit dans
#             semos_ledger_concurrency_test.rb, hors transaction de test) ;
#   ISC-219 — le solde n'est jamais stocké, il se dérive des écritures ;
#   D5      — chaque écriture est chaînée à la précédente, toute réécriture se voit ;
#   ISC-209 — un User IA n'a pas de portefeuille ; ISC-228 — l'anonymisation
#             neutralise les textes sans toucher au registre.
class SemosLedgerTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @hub.ensure_default_poles!
    @policy = @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
    SemosAccount.ensure_for!(@hub)
    @emission = SemosAccount.system!(@hub, :emission)
    @pot = SemosAccount.system!(@hub, :community_pot)
    @burn = SemosAccount.system!(@hub, :burn)
    @academy = SemosAccount.for_pole!(@hub.poles.find_by!(canonical_key: "academy"))
    @alice = wallet!(members(:one_member))
    @bob = wallet!(members(:two_member))
  end

  def wallet!(member)
    SemosAccount.create!(hub: @hub, kind: "member", member: member, activated_at: Time.current)
  end

  def grant!(account, cents, kind: "volunteer_grant")
    Semos::Ledger.post!(debit: @emission, credit: account, amount_cents: cents, kind: kind)
  end

  # ---------------------------------------------------------------- comptes

  test "le hub reçoit ses trois comptes système et un portefeuille par pôle, une seule fois" do
    SemosAccount.ensure_for!(@hub)
    assert_equal 1, @hub.semos_accounts.where(kind: "emission").count
    assert_equal 1, @hub.semos_accounts.where(kind: "community_pot").count
    assert_equal 1, @hub.semos_accounts.where(kind: "burn").count
    assert_equal @hub.poles.count, @hub.semos_accounts.where(kind: "pole").count
  end

  test "un membre n'a qu'un portefeuille ouvert, tous hubs confondus" do
    other = hubs(:catalunya)
    dup = SemosAccount.new(hub: other, kind: "member", member: members(:one_member))
    assert_not dup.valid?
    assert_raises(ActiveRecord::RecordNotUnique) { dup.save!(validate: false) }
  end

  test "la base refuse un compte dont le propriétaire ne correspond pas à sa sorte" do
    assert_raises(ActiveRecord::StatementInvalid) do
      SemosAccount.new(hub: @hub, kind: "member").save!(validate: false)
    end
  end

  test "ISC-209 — un User IA n'a pas d'identité membre, donc pas de portefeuille" do
    nova = User.create!(email_address: "nova-semos@terranova.test", full_name: "Nova", kind: "ai", password: SecureRandom.hex(16))
    assert_nil nova.member
    assert_nil SemosAccount.wallet_of(nova.member)
    assert_not SemosAccount.new(hub: @hub, kind: "member", member: nil).valid?
  end

  test "un compte ne se détruit pas" do
    assert_not @alice.destroy
    assert SemosAccount.exists?(@alice.id)
  end

  # --------------------------------------------------- ISC-216 double écriture

  test "ISC-216 — une écriture débite un compte et en crédite un autre, d'un montant positif" do
    entry = grant!(@alice, 250)
    assert_equal @emission, entry.debit_account
    assert_equal @alice, entry.credit_account
    assert_equal 250, entry.amount_cents
    assert_equal 250, @alice.balance_cents
    assert_equal(-250, @emission.balance_cents)
  end

  test "ISC-216 — montant nul ou négatif refusé par le grand livre ET par la base" do
    assert_raises(Semos::Ledger::Refused) { grant!(@alice, 0) }
    assert_raises(Semos::Ledger::Refused) { grant!(@alice, -10) }
    assert_raises(Semos::Ledger::Refused) { Semos::Ledger.post!(debit: @alice, credit: @alice, amount_cents: 10, kind: "transfer") }

    entry = grant!(@alice, 100)
    assert_raises(ActiveRecord::StatementInvalid) do
      SemosEntry.where(id: entry.id).update_all(amount_cents: 0)
    end
  end

  test "ISC-216 — la somme de tous les soldes est toujours nulle" do
    grant!(@alice, 1_000)
    grant!(@bob, 300, kind: "initial_grant")
    Semos::Ledger.post!(debit: @emission, credit: @pot, amount_cents: 700, kind: "invoice_fee")
    Semos::Ledger.post!(debit: @alice, credit: @bob, amount_cents: 200, kind: "transfer")
    Semos::Ledger.post!(debit: @bob, credit: @academy, amount_cents: 300, kind: "purchase")
    Semos::Ledger.post!(debit: @alice, credit: @burn, amount_cents: 24, kind: "demurrage")

    assert_equal 0, @hub.semos_accounts.reload.sum { |a| a.balance_cents }
  end

  test "une sorte d'écriture ne relie que les comptes prévus" do
    assert_raises(Semos::Ledger::Refused) { Semos::Ledger.post!(debit: @emission, credit: @alice, amount_cents: 10, kind: "transfer") }
    assert_raises(Semos::Ledger::Refused) { Semos::Ledger.post!(debit: @emission, credit: @alice, amount_cents: 10, kind: "invoice_fee") }
    assert_raises(Semos::Ledger::Refused) { Semos::Ledger.post!(debit: @burn, credit: @alice, amount_cents: 10, kind: "demurrage") }
    assert_raises(Semos::Ledger::Refused) { Semos::Ledger.post!(debit: @emission, credit: @alice, amount_cents: 10, kind: "inconnue") }
  end

  test "un hub sans règle Semos en vigueur n'a pas de Semos" do
    other = hubs(:catalunya)
    SemosAccount.ensure_for!(other)
    wallet = SemosAccount.create!(hub: other, kind: "member", member: Member.create!(email: "x@semos.test", name: "X", locale: "fr"))
    error = assert_raises(Semos::Ledger::Refused) do
      Semos::Ledger.post!(debit: SemosAccount.system!(other, :emission), credit: wallet, amount_cents: 100, kind: "initial_grant")
    end
    assert_match "règle Semos", error.message
  end

  test "une écriture ne se date pas dans le futur" do
    assert_raises(Semos::Ledger::Refused) do
      Semos::Ledger.post!(debit: @emission, credit: @alice, amount_cents: 10, kind: "volunteer_grant", occurred_on: Date.tomorrow)
    end
  end

  # ------------------------------------------- ISC-217 immuabilité + contre-passation

  test "ISC-217 — une écriture enregistrée ne se modifie pas et ne s'efface pas" do
    entry = grant!(@alice, 100)
    assert_raises(ActiveRecord::ReadOnlyRecord) { entry.update!(amount_cents: 1_000) }
    assert_raises(ActiveRecord::ReadOnlyRecord) { entry.destroy }
    assert_raises(ActiveRecord::ReadOnlyRecord) { SemosEntry.find(entry.id).destroy! }
    assert_equal 100, entry.reload.amount_cents
  end

  test "ISC-217 — la contre-passation est le miroir visible de l'écriture, et ne se fait qu'une fois" do
    entry = grant!(@alice, 400)
    reversal = Semos::Ledger.reverse!(entry, memo: "heures déclarées deux fois")

    assert_equal "reversal", reversal.kind
    assert_equal entry, reversal.reversed_entry
    assert_equal @alice, reversal.debit_account
    assert_equal @emission, reversal.credit_account
    assert_equal 0, @alice.balance_cents
    assert entry.reload.reversed?
    assert_equal 2, @alice.entries.count, "l'erreur et sa correction restent toutes deux dans l'historique"

    assert_raises(Semos::Ledger::Refused) { Semos::Ledger.reverse!(entry) }
    assert_raises(Semos::Ledger::Refused) { Semos::Ledger.reverse!(reversal) }
  end

  test "ISC-217 — une contre-passation passe outre le plancher : une erreur reste toujours corrigeable" do
    entry = grant!(@alice, 300)
    Semos::Ledger.post!(debit: @alice, credit: @bob, amount_cents: 300, kind: "transfer")
    Semos::Ledger.reverse!(entry, memo: "crédit erroné, déjà dépensé")
    assert_equal(-300, @alice.balance_cents)
  end

  test "une contre-passation qui n'est pas le miroir exact est refusée" do
    entry = grant!(@alice, 300)
    assert_raises(Semos::Ledger::Refused) do
      Semos::Ledger.post!(debit: @alice, credit: @emission, amount_cents: 200, kind: "reversal", reversed_entry: entry)
    end
  end

  # ----------------------------------------------------- plancher et gel

  test "le plancher d'un membre vient de la règle du hub : −5 Semos" do
    assert_equal(-500, @alice.floor_cents)
    Semos::Ledger.post!(debit: @alice, credit: @bob, amount_cents: 500, kind: "transfer")
    assert_equal(-500, @alice.balance_cents)

    error = assert_raises(Semos::Ledger::FloorReached) do
      Semos::Ledger.post!(debit: @alice, credit: @bob, amount_cents: 1, kind: "transfer")
    end
    assert_match "plancher à -5 Semos", error.message
    assert_equal(-500, @alice.balance_cents, "le refus n'a rien écrit")
  end

  test "un pôle et le pot commun ne descendent jamais sous zéro ; l'émission n'a pas de plancher" do
    grant!(@alice, 100)
    Semos::Ledger.post!(debit: @alice, credit: @academy, amount_cents: 100, kind: "purchase")
    assert_raises(Semos::Ledger::FloorReached) do
      Semos::Ledger.post!(debit: @pot, credit: @alice, amount_cents: 1, kind: "pot_payout")
    end
    assert_nil @emission.floor_cents
    grant!(@bob, 1_000_000)
    assert_equal(-1_000_100, @emission.balance_cents)
  end

  test "un portefeuille gelé ne dépense plus, mais reçoit encore" do
    grant!(@alice, 500)
    @alice.freeze_wallet!
    assert_raises(Semos::Ledger::Refused) { Semos::Ledger.post!(debit: @alice, credit: @bob, amount_cents: 100, kind: "transfer") }
    grant!(@alice, 100)
    assert_equal 600, @alice.balance_cents
  end

  test "une règle plus récente change le plancher sans réécrire le passé" do
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.current, member_floor_cents: -1_500))
    assert_equal(-1_500, @alice.floor_cents)
    assert_equal(-500, @alice.floor_cents(on: Date.new(2026, 2, 1)))
  end

  # ------------------------------------------------------ ISC-219 solde dérivé

  test "ISC-219 — aucun solde stocké : il se recalcule, y compris à une date passée" do
    assert_not SemosAccount.column_names.include?("balance_cents")
    grant!(@alice, 300)
    Semos::Ledger.post!(debit: @emission, credit: @alice, amount_cents: 200, kind: "history_grant", occurred_on: 10.days.ago.to_date)
    assert_equal 500, @alice.balance_cents
    assert_equal 200, @alice.balance_cents(as_of: 5.days.ago.to_date)
  end

  # --------------------------------------------------------- D5 chaînage

  test "D5 — chaque écriture porte l'empreinte de la précédente, et la chaîne se vérifie" do
    first = grant!(@alice, 100)
    second = grant!(@bob, 200)
    third = Semos::Ledger.post!(debit: @alice, credit: @bob, amount_cents: 50, kind: "transfer")

    assert_equal SemosEntry::GENESIS_HASH, first.prev_hash
    assert_equal first.entry_hash, second.prev_hash
    assert_equal second.entry_hash, third.prev_hash
    assert_equal [ 1, 2, 3 ], [ first, second, third ].map(&:sequence)

    result = Semos::Ledger.verify_chain
    assert result.ok?
    assert_equal 3, result.checked
  end

  test "D5 — une écriture réécrite directement en base casse la chaîne, et la vérification dit où" do
    grant!(@alice, 100)
    tampered = grant!(@bob, 200)
    grant!(@alice, 300)

    SemosEntry.where(id: tampered.id).update_all(amount_cents: 20_000)
    result = Semos::Ledger.verify_chain
    assert_not result.ok?
    assert_equal tampered.sequence, result.broken_at
    assert_equal :altered_entry, result.reason
  end

  test "D5 — une écriture supprimée en base casse la chaîne" do
    grant!(@alice, 100)
    removed = grant!(@bob, 200)
    grant!(@alice, 300)

    SemosEntry.where(id: removed.id).delete_all
    result = Semos::Ledger.verify_chain
    assert_not result.ok?
    assert_equal :missing_entry, result.reason
  end

  test "D5 — chaque écriture garde la règle qui l'a produite" do
    entry = grant!(@alice, 100)
    assert_equal @policy, entry.policy
    assert_equal 300, entry.policy_snapshot["demurrage_rate_bp"]
    assert_equal(-500, entry.policy_snapshot["member_floor_cents"])
  end

  # ------------------------------------------------------------ règles datées

  test "une règle en vigueur ne se corrige pas ; une règle à venir, si" do
    assert_raises(ActiveRecord::ReadOnlyRecord) { @policy.update!(demurrage_rate_bp: 200) }
    future = @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: 1.month.from_now.to_date))
    future.update!(demurrage_rate_bp: 200)
    assert_equal 200, future.reload.demurrage_rate_bp
    assert_equal @policy, SemosPolicy.current_for(@hub)
  end

  # ------------------------------------------------------- ISC-228 anonymisation

  test "ISC-228 — anonymiser un membre neutralise ses textes, garde le registre intact" do
    portal_only = Member.create!(email: "carla@semos.test", name: "Carla", locale: "fr")
    carla = wallet!(portal_only)
    Semos::Ledger.post!(debit: @emission, credit: carla, amount_cents: 200, kind: "volunteer_grant",
      memo: "Carla, chantier chez sa voisine rue des Lilas", source_label: "Taille chez Carla")

    portal_only.anonymize!
    entry = carla.entries.first
    assert_nil entry.memo
    assert_nil entry.source_label
    assert_equal 200, carla.balance_cents
    assert Semos::Ledger.verify_chain.ok?, "les textes sont hors de l'empreinte : la chaîne tient"
  end

  test "un membre qui a un portefeuille ne se détruit pas" do
    portal_only = Member.create!(email: "dora@semos.test", name: "Dora", locale: "fr")
    wallet!(portal_only)
    assert_not portal_only.destroy
  end
end
