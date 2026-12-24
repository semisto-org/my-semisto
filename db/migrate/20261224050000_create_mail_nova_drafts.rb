# Nova in the Mail space (Michael, 2026-12-23): the answer she prepares for a
# conversation, that a person reads again and sends, and her comments, which
# hold their place while she is thinking.
class CreateMailNovaDrafts < ActiveRecord::Migration[8.1]
  def change
    create_table :mail_nova_drafts do |t|
      # One per conversation: asked again, she starts over.
      t.references :mail_conversation, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.references :asker, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :last_seen, foreign_key: { to_table: :mail_messages, on_delete: :nullify }
      t.string :status, null: false, default: "working"
      # What the asker had written or asked for.
      t.text :notes
      t.text :body
      t.jsonb :sources, null: false, default: []
      t.timestamps
    end

    add_column :mail_comments, :thinking_since, :datetime
  end
end
