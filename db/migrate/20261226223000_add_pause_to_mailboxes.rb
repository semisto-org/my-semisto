# When Google asks a mailbox to slow down, and what its log still asks for: a
# hundred emails archived at once are looked at over several minutes.
class AddPauseToMailboxes < ActiveRecord::Migration[8.1]
  def change
    add_column :mailboxes, :paused_until, :datetime
    add_column :mailboxes, :pending_threads, :string, array: true, null: false, default: []
  end
end
