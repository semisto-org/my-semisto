# « À compléter » can also look in one's own mailbox (Michael, 2026-12-30). What
# comes from there carries its mailbox: only its owner sees it, and it is erased
# with the mailbox. Without one, a suggestion belongs to the whole hub.
class AddMailboxToContactSuggestions < ActiveRecord::Migration[8.1]
  def change
    add_reference :contact_suggestions, :mailbox, foreign_key: { on_delete: :cascade }
    remove_index :contact_suggestions, [ :hub_id, :key ], unique: true
    add_index :contact_suggestions, [ :hub_id, :key ], unique: true, where: "mailbox_id IS NULL"
    add_index :contact_suggestions, [ :mailbox_id, :key ], unique: true, where: "mailbox_id IS NOT NULL"
  end
end
