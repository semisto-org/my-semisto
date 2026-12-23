# A conversation changes mailbox (2026-12-23): its emails are placed in the other
# Gmail mailbox, then leave the first one. While they travel, the conversation
# has no Gmail thread.
class CreateMailTransfers < ActiveRecord::Migration[8.1]
  def change
    create_table :mail_transfers do |t|
      t.references :mail_conversation, null: false, foreign_key: { on_delete: :cascade }
      t.references :from_mailbox, null: false, foreign_key: { to_table: :mailboxes, on_delete: :cascade }
      t.references :to_mailbox, null: false, foreign_key: { to_table: :mailboxes, on_delete: :cascade }
      t.references :author, foreign_key: { to_table: :users, on_delete: :nullify }
      t.string :from_thread_id, null: false
      t.string :to_thread_id
      t.string :status, null: false, default: "moving"
      # Gmail id left behind => Gmail id where it now stands.
      t.jsonb :carried, null: false, default: {}
      # Those we placed ourselves; the others were already there.
      t.string :copies, null: false, array: true, default: []
      t.timestamps
      t.index %i[from_mailbox_id from_thread_id]
      t.index %i[to_mailbox_id to_thread_id]
    end

    change_column_null :mail_conversations, :gmail_thread_id, true
  end
end
