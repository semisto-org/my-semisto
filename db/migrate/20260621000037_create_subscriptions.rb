class CreateSubscriptions < ActiveRecord::Migration[8.1]
  def change
    create_table :subscriptions do |t|
      t.references :subscribable, polymorphic: true, null: false
      t.references :user, null: false, foreign_key: true

      t.timestamps
    end
    add_index :subscriptions, [ :subscribable_type, :subscribable_id, :user_id ], unique: true, name: "idx_subscriptions_unique"
  end
end
