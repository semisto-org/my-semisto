class CreatePaymentPlans < ActiveRecord::Migration[8.1]
  def change
    create_table :payment_plans do |t|
      t.references :participant, null: false, foreign_key: true
      t.timestamps
    end

    create_table :payment_installments do |t|
      t.references :payment_plan, null: false, foreign_key: true
      t.string :label
      t.integer :amount_cents, null: false, default: 0
      t.date :due_on
      t.timestamps
    end
  end
end
