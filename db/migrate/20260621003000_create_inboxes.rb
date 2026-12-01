class CreateInboxes < ActiveRecord::Migration[8.1]
  def change
    create_table :inboxes do |t|
      t.string :token, null: false

      t.timestamps
    end
    add_index :inboxes, :token, unique: true
  end
end
