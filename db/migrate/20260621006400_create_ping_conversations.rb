class CreatePingConversations < ActiveRecord::Migration[8.1]
  def change
    create_table :ping_conversations do |t|
      t.references :hub, null: false, foreign_key: true
      t.timestamps
    end

    create_table :ping_participants do |t|
      t.references :ping_conversation, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.timestamps
    end
    add_index :ping_participants, [ :ping_conversation_id, :user_id ], unique: true, name: "idx_ping_participants_unique"

    create_table :ping_messages do |t|
      t.references :ping_conversation, null: false, foreign_key: true
      t.references :creator, null: false, foreign_key: { to_table: :users }
      t.text :body, null: false
      t.timestamps
    end
  end
end
