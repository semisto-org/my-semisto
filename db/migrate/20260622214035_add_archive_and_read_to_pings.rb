class AddArchiveAndReadToPings < ActiveRecord::Migration[8.1]
  def change
    add_column :ping_conversations, :archived_at, :datetime # ISC-73 (irreversible archive)
    add_column :ping_participants, :last_read_at, :datetime  # ISC-74 (read/unread)
  end
end
