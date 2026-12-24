# What someone signs their emails with, in one hub.
class CreateMailSignatures < ActiveRecord::Migration[8.1]
  def change
    create_table :mail_signatures do |t|
      t.references :hub, null: false, foreign_key: true, index: false
      t.references :user, null: false, foreign_key: true
      t.text :body, null: false
      t.timestamps
      t.index %i[hub_id user_id], unique: true
    end
  end
end
