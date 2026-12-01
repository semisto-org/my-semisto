require "test_helper"

# ISC-218 — LA DOUBLE DÉPENSE. Deux dépenses lancées en même temps sur un
# portefeuille qui ne peut en payer qu'une : une seule passe, l'autre bute sur le
# plancher. Le plancher se vérifie SOUS VERROU de compte ; sans ce verrou, les
# deux lisent le même solde et passent ensemble.
#
# Hors transaction de test, exprès : dans la transaction partagée d'un test
# ordinaire, tous les fils parlent sur la même connexion et aucun verrou ne
# s'exerce — le test passerait sans rien prouver. Chaque fil prend donc sa
# propre connexion, et le test range derrière lui ce qu'il a écrit.
class SemosLedgerConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @hub = hubs(:wallonie)
    @hub.semos_policies.create!(SemosPolicy::RATIFIED_2026_09_20.merge(effective_from: Date.new(2026, 1, 1)))
    @emission = SemosAccount.system!(@hub, :emission)
    @payer = SemosAccount.create!(hub: @hub, kind: "member", member: members(:one_member))
    @payees = Array.new(4) do |i|
      SemosAccount.create!(hub: @hub, kind: "member", member: Member.create!(email: "payee-#{i}@semos.test", name: "Payee #{i}", locale: "fr"))
    end
    Semos::Ledger.post!(debit: @emission, credit: @payer, amount_cents: 500, kind: "volunteer_grant")
  end

  teardown do
    SemosEntry.delete_all
    SemosAccount.delete_all
    SemosPolicy.delete_all
    Member.where("email LIKE ?", "payee-%@semos.test").delete_all
  end

  test "ISC-218 — quatre dépenses simultanées de 8 Semos sur un solde de 5 (plancher −5) : une seule passe" do
    gate = Queue.new
    results = @payees.map do |payee|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          gate.pop
          Semos::Ledger.post!(debit: @payer.id, credit: payee.id, amount_cents: 800, kind: "transfer")
          :ok
        rescue Semos::Ledger::FloorReached
          :refused
        end
      end
    end
    @payees.size.times { gate << :go }
    outcomes = results.map(&:value)

    assert_equal 1, outcomes.count(:ok), outcomes.inspect
    assert_equal 3, outcomes.count(:refused)
    assert_equal(-300, @payer.balance_cents)
    assert Semos::Ledger.verify_chain.ok?, "les écritures concurrentes se suivent sans trou dans la chaîne"
  end

  test "des écritures simultanées sur des comptes différents gardent une chaîne sans trou ni doublon" do
    threads = @payees.map do |payee|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          3.times { Semos::Ledger.post!(debit: @emission.id, credit: payee.id, amount_cents: 100, kind: "volunteer_grant") }
        end
      end
    end
    threads.each(&:join)

    assert_equal (1..13).to_a, SemosEntry.order(:sequence).pluck(:sequence)
    assert Semos::Ledger.verify_chain.ok?
  end
end
