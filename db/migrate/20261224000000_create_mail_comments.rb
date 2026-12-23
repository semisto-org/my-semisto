# What the team says to itself under an email (2026-12-23); nobody outside ever
# reads it. And a notification may speak of a conversation of the Mail space,
# which has no recording.
class CreateMailComments < ActiveRecord::Migration[8.1]
  def change
    create_table :mail_comments do |t|
      t.references :mail_conversation, null: false, foreign_key: { on_delete: :cascade }
      t.references :creator, foreign_key: { to_table: :users, on_delete: :nullify }
      t.text :body, null: false
      t.datetime :edited_at
      t.timestamps
    end

    add_reference :notifications, :mail_conversation, foreign_key: { on_delete: :cascade }
  end
end
