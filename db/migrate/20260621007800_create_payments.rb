class CreatePayments < ActiveRecord::Migration[8.1]
  def change
    create_table :payments do |t|
      t.references :participant, null: false, foreign_key: true
      t.integer :amount_cents, null: false, default: 0
      t.string :status, null: false, default: "pending"
      t.string :kind
      t.datetime :paid_at
      t.string :reference

      t.timestamps
    end
  end
end
