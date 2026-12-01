# A campfire line is authored by a User OR a Chatbot (issue #49). This makes
# `creator_id` nullable and adds an optional `chatbot_id` author. STRUCTURAL —
# the same nullable-author shape is the base for #32 (Voice Notes).
class AddChatbotAuthorToCampfireLines < ActiveRecord::Migration[8.1]
  def up
    create_table :chatbots do |t|
      t.references :campfire, null: false, foreign_key: true, index: true
      t.string :name, null: false
      t.string :service, null: false, default: "api"
      t.string :token, null: false
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :chatbots, :token, unique: true

    # A line now has an optional User author and an optional Chatbot author.
    change_column_null :campfire_lines, :creator_id, true
    add_reference :campfire_lines, :chatbot, null: true, foreign_key: true, index: true
  end

  def down
    remove_reference :campfire_lines, :chatbot, foreign_key: true
    change_column_null :campfire_lines, :creator_id, false
    drop_table :chatbots
  end
end
