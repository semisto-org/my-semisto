class CreateProjects < ActiveRecord::Migration[8.1]
  def change
    create_table :projects do |t|
      t.references :hub, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.string :kind, null: false
      t.string :access, null: false, default: "invite_only"
      t.string :status, null: false, default: "active"
      t.string :color
      t.references :creator, null: false, foreign_key: { to_table: :users }
      t.date :starts_on
      t.date :ends_on

      t.timestamps
    end
    add_index :projects, [ :hub_id, :status ]
  end
end
