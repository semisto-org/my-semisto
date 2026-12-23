# Writing from the Mail space (2026-12-23). A delivery is an email someone wrote
# here, from the moment they press « Envoyer » until it stands in its
# conversation: ten seconds to change one's mind, then Gmail. A presence says who
# has a conversation open right now, so that two people do not answer it.
class CreateMailDeliveries < ActiveRecord::Migration[8.1]
  def change
    create_table :mail_deliveries do |t|
      t.references :mailbox, null: false, foreign_key: { on_delete: :cascade }, index: false
      # Nil for a new email, until Gmail has given it a thread.
      t.references :mail_conversation, foreign_key: { on_delete: :cascade }
      t.references :author, foreign_key: { to_table: :users, on_delete: :nullify }
      # The latest email of the conversation when it was written.
      t.references :last_seen, foreign_key: { to_table: :mail_messages, on_delete: :nullify }
      t.string :status, null: false, default: "queued"
      t.string :problem
      t.jsonb :to_people, null: false, default: []
      t.jsonb :cc_people, null: false, default: []
      t.string :subject
      t.text :body_text, null: false
      # What becomes of the conversation once it has left.
      t.string :then_status, null: false, default: "done"
      t.date :waiting_until
      t.datetime :send_at, null: false
      t.string :gmail_id
      t.string :gmail_thread_id
      t.datetime :filed_at
      t.timestamps
    end
    add_index :mail_deliveries, %i[mailbox_id status]

    create_table :mail_presences do |t|
      t.references :mail_conversation, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.boolean :writing, null: false, default: false
      t.datetime :seen_at, null: false
    end
    add_index :mail_presences, %i[mail_conversation_id user_id], unique: true
  end
end
