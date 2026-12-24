# « Réponses types » (Michael, 2026-12-23): the texts a mailbox sends again and
# again, written once by the team.
class CreateMailTemplates < ActiveRecord::Migration[8.1]
  def change
    create_table :mail_templates do |t|
      t.references :mailbox, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false
      t.text :body, null: false
      t.timestamps
    end
  end
end
