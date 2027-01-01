# A list of the hub's « Tâches » section can look like a small project: an
# objective, someone responsible, an end date (its steps are its groups), some
# files, and, like a message of the hub, an access kept to some groups.
class AddMiniProjectsToTodolists < ActiveRecord::Migration[8.1]
  def change
    change_table :todolists, bulk: true do |t|
      t.boolean :mini_project, default: false, null: false
      t.string :objective
      t.date :ends_on
      t.references :responsible, foreign_key: { to_table: :users, on_delete: :nullify }
    end

    create_table :todolist_group_grants do |t|
      t.references :recording, null: false, foreign_key: { on_delete: :cascade }
      t.references :group, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps
      t.index [ :recording_id, :group_id ], unique: true, name: "index_todolist_group_grants_uniqueness"
    end
  end
end
