# A personal mailbox (Michael, 2026-12-23): its owner connects it from the Mail
# space and is the only one to see it. Without an owner, a mailbox is shared.
class AddOwnerToMailboxes < ActiveRecord::Migration[8.1]
  def change
    add_reference :mailboxes, :owner, foreign_key: { to_table: :users, on_delete: :cascade }, index: false
    add_index :mailboxes, %i[owner_id hub_id], unique: true
  end
end
