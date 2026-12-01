class CreatePushSubscriptions < ActiveRecord::Migration[8.1]
  def change
    create_table :push_subscriptions do |t|
      t.references :user, null: false, foreign_key: true
      t.string :endpoint, null: false
      t.string :p256dh_key
      t.string :auth_key

      t.timestamps
    end
    add_index :push_subscriptions, :endpoint, unique: true
  end
end
