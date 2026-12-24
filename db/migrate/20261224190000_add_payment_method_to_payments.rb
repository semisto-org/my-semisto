# How a payment came in (Bancontact, card, transfer, cash…): the registrations
# list shows an icon for it (Michael, 2026-12-24). Null on older payments, read
# by `Payment#method_key`; nothing is backfilled.
class AddPaymentMethodToPayments < ActiveRecord::Migration[8.1]
  def change
    add_column :payments, :payment_method, :string
  end
end
