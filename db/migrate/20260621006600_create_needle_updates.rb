class CreateNeedleUpdates < ActiveRecord::Migration[8.1]
  def change
    create_table :needle_updates do |t|
      t.references :project, null: false, foreign_key: true
      t.references :person, null: false, foreign_key: { to_table: :users }
      t.string :status, null: false
      t.text :note

      t.timestamps
    end
  end
end
