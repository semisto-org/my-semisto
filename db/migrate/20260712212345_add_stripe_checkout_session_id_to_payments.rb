class AddStripeCheckoutSessionIdToPayments < ActiveRecord::Migration[8.1]
  def change
    add_column :payments, :stripe_checkout_session_id, :string
    add_index :payments, :stripe_checkout_session_id
  end
end
