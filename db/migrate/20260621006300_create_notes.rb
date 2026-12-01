class CreateNotes < ActiveRecord::Migration[8.1]
  def change
    create_table :notes do |t|
      t.references :user, null: false, foreign_key: true
      t.references :hub, null: false, foreign_key: true
      t.string :title

      t.timestamps
    end
  end
end
