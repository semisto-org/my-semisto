# Who has read what in the Mail space: « non lu » is each person's own, like in
# their own mailbox, while the status and the assignee are shared.
class CreateMailReads < ActiveRecord::Migration[8.1]
  def change
    create_table :mail_reads do |t|
      t.references :mail_conversation, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.datetime :read_at, null: false
    end
    add_index :mail_reads, %i[mail_conversation_id user_id], unique: true
  end
end
