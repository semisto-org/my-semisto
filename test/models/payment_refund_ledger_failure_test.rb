require "test_helper"

# Le remboursement est parti chez Stripe : une erreur SQL dans l'écriture
# comptable qui le suit (la création concurrente du compte « Stripe », par
# exemple) ne doit JAMAIS laisser le paiement `paid`. Sans point de sauvegarde,
# PostgreSQL avortait la transaction du verrou, le `rescue` du grand livre
# l'avalait, et Rails changeait le COMMIT en ROLLBACK silencieux : argent rendu,
# paiement resté encaissé, aucune erreur.
#
# Hors transaction de test, exprès : dans la transaction d'un test ordinaire,
# le COMMIT du verrou n'est qu'un savepoint relâché et le défaut ne se voit pas.
# Le test range derrière lui ce qu'il a écrit.
class PaymentRefundLedgerFailureTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  FakeRefund = Struct.new(:id, :charge, :amount)

  setup do
    @snapshot = max_ids
    @hub = hubs(:wallonie)
    @contact = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Exemple", email: "iris-ledger@exemple.org")
    @participant = Participant.create!(contact: @contact, status: "registered", source: "manual")
    @refund = ->(*_args, **_opts) { FakeRefund.new("re_ledger", "ch_ledger", 35_000) }
    # Une vraie erreur PostgreSQL : elle avorte la transaction en cours.
    @ledger_fails = ->(**_kw) { ActiveRecord::Base.connection.execute("SELECT * FROM table_absente_du_grand_livre") }
  end

  # Ce que le test écrit (le paiement, sa recette, le projet HQ du hub, son
  # compte « Stripe »…) touche bien des tables : on note où en est chacune avant,
  # et on retire tout ce qui est apparu après, contraintes suspendues le temps
  # du ménage. Le banc suivant retrouve la base telle que les fixtures la posent.
  teardown do
    conn = ActiveRecord::Base.connection
    conn.disable_referential_integrity do
      @snapshot.each { |table, max| conn.execute("DELETE FROM #{conn.quote_table_name(table)} WHERE id > #{max.to_i}") }
    end
  end

  def max_ids
    conn = ActiveRecord::Base.connection
    (conn.tables - %w[schema_migrations ar_internal_metadata]).select { |t| conn.columns(t).any? { |c| c.name == "id" && c.type.in?(%i[integer bigint]) } }
                                                               .index_with { |t| conn.select_value("SELECT COALESCE(MAX(id), 0) FROM #{conn.quote_table_name(t)}") }
  end

  def stripe_payment(intent)
    @participant.payments.create!(amount_cents: 35_000, status: "paid", paid_at: Time.current, stripe_payment_intent_id: intent)
  end

  test "a SQL error in the ledger write leaves the payment refunded" do
    payment = stripe_payment("pi_ledger_1")
    stub_singleton(Stripe::Refund, :create, @refund) do
      stub_singleton(StripeLedger, :record_refund!, @ledger_fails) { payment.refund! }
    end

    payment.reload
    assert payment.refunded?, "the money left at Stripe: the payment must say so"
    assert_equal "re_ledger", payment.stripe_refund_id
  end

  test "the same holds under the API's own lock transaction" do
    payment = stripe_payment("pi_ledger_2")
    stub_singleton(Stripe::Refund, :create, @refund) do
      stub_singleton(StripeLedger, :record_refund!, @ledger_fails) do
        Payment.transaction do
          payment.lock!
          payment.refund!
        end
      end
    end

    payment.reload
    assert payment.refunded?
    assert_equal "re_ledger", payment.stripe_refund_id
  end
end
