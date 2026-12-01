# « Garder de côté » un message de la Messagerie (Michael, 2026-11-04, l'outil
# « Save for later / Bookmark » de Slack) : une marque personnelle posée sur une
# ligne de salon ou un message direct, avec un état « traité ».
class CreateSavedMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :saved_messages do |t|
      t.references :user, null: false, foreign_key: true
      t.references :hub, null: false, foreign_key: true
      t.string :message_type, null: false
      t.bigint :message_id, null: false
      t.datetime :completed_at
      t.references :personal_reminder, foreign_key: { on_delete: :nullify }
      t.timestamps
    end
    add_index :saved_messages, %i[user_id message_type message_id], unique: true, name: "idx_saved_messages_unique"
    add_index :saved_messages, %i[message_type message_id]
    add_index :saved_messages, %i[user_id hub_id completed_at], name: "index_saved_messages_on_owner_and_state"
  end
end
