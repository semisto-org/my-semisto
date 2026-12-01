class AddGroupAndReplyToPings < ActiveRecord::Migration[8.1]
  def change
    # Group ping name (ISC-71) — nil for 1:1, custom for named groups.
    add_column :ping_conversations, :name, :string

    # Reply-with-quote (ISC-67) — self-referential link to the quoted message.
    add_reference :ping_messages, :reply_to, foreign_key: { to_table: :ping_messages }, null: true
  end
end
