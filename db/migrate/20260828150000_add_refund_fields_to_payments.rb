class AddRefundFieldsToPayments < ActiveRecord::Migration[8.1]
  def change
    add_column :payments, :refunded_at, :datetime
    add_column :payments, :stripe_refund_id, :string
  end
end
