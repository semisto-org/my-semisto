class CreateFolders < ActiveRecord::Migration[8.1]
  def change
    create_table :folders do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :name, null: false
      t.string :color

      t.timestamps
    end
    add_reference :projects, :folder, foreign_key: true
  end
end
