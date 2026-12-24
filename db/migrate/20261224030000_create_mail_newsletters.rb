# The newsletters of the Mail space (Michael, 2026-12-23): a letter filed once
# leaves the mailboxes, its past issues and the next ones, whichever mailbox
# receives them. A letter is recognised by its list (`list_id`), by its sender
# when it names no list of its own.
class CreateMailNewsletters < ActiveRecord::Migration[8.1]
  def change
    create_table :mail_newsletters do |t|
      t.references :hub, null: false, foreign_key: { on_delete: :cascade }
      t.references :author, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :unsubscribed_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.datetime :unsubscribed_at
      t.string :name, null: false
      t.string :list_id
      t.string :sender_email
      # Of this sender, only what was sent to a list.
      t.boolean :lists_only, null: false, default: false
      t.timestamps
      t.index %i[hub_id list_id], unique: true
      t.index %i[hub_id sender_email], unique: true
    end

    add_reference :mail_conversations, :mail_newsletter, foreign_key: { on_delete: :nullify }
    # The same issue received in a second mailbox: only the first one is shown.
    add_reference :mail_conversations, :issue_of, foreign_key: { to_table: :mail_conversations, on_delete: :nullify }
    # Archived in Gmail under the label « Newsletters ».
    add_column :mail_conversations, :filed_in_gmail, :boolean, null: false, default: false
    add_column :mailboxes, :newsletters_label_id, :string
    # How to leave the list: {url, one_click, mailto}, {} when the email does not
    # say, null when nobody has looked.
    add_column :mail_messages, :unsubscribe, :jsonb
    add_index :mail_messages, :list_id, where: "list_id IS NOT NULL"
    add_index :mail_messages, :from_email
  end
end
