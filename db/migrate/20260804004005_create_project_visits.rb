class CreateProjectVisits < ActiveRecord::Migration[8.1]
  def change
    create_table :project_visits do |t|
      t.references :user, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true
      t.datetime :visited_at, null: false
      t.timestamps
    end
    add_index :project_visits, [ :user_id, :project_id ], unique: true
    add_index :project_visits, [ :user_id, :visited_at ]
  end
end
