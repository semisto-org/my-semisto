# The trash of the Mail space: what was deleted or reported as spam, by whom, and
# what Gmail is known to hold (`gmail_bin`), which follows a moment later.
class AddBinToMailConversations < ActiveRecord::Migration[8.1]
  def change
    add_column :mail_conversations, :bin, :string
    add_column :mail_conversations, :gmail_bin, :string
    add_column :mail_conversations, :binned_at, :datetime
    add_reference :mail_conversations, :binned_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
    add_index :mail_conversations, %i[mailbox_id binned_at], where: "bin IS NOT NULL"
  end
end
