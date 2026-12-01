class AddStripeFieldsToPayments < ActiveRecord::Migration[8.1]
  def up
    # `pay_token` : jeton non devinable qui adresse la page de paiement publique
    # (`/payer/:token`). `stripe_payment_intent_id` : id du PaymentIntent Stripe,
    # clé d'idempotence du webhook `payment_intent.succeeded`.
    add_column :payments, :pay_token, :string unless column_exists?(:payments, :pay_token)
    add_column :payments, :stripe_payment_intent_id, :string unless column_exists?(:payments, :stripe_payment_intent_id)

    add_index :payments, :pay_token, unique: true unless index_exists?(:payments, :pay_token)
    add_index :payments, :stripe_payment_intent_id, unique: true unless index_exists?(:payments, :stripe_payment_intent_id)

    # Backfill des paiements existants (has_secure_token ne s'exécute qu'à la création).
    say_with_time "Backfilling payments.pay_token" do
      Payment.reset_column_information
      Payment.where(pay_token: nil).find_each do |payment|
        payment.update_columns(pay_token: SecureRandom.base58(24))
      end
    end
  end

  def down
    remove_index :payments, :stripe_payment_intent_id if index_exists?(:payments, :stripe_payment_intent_id)
    remove_index :payments, :pay_token if index_exists?(:payments, :pay_token)
    remove_column :payments, :stripe_payment_intent_id if column_exists?(:payments, :stripe_payment_intent_id)
    remove_column :payments, :pay_token if column_exists?(:payments, :pay_token)
  end
end
