class AddRecurrenceToTodos < ActiveRecord::Migration[8.1]
  def change
    # Mêmes noms de colonnes que `schedule_entries` : le vocabulaire de la
    # récurrence n'existe qu'à un endroit dans l'app (#601).
    add_column :todos, :recurrence, :string, default: "none", null: false
    add_column :todos, :recurrence_config, :jsonb, default: {}, null: false
    add_column :todos, :recurrence_role, :string, default: "standalone", null: false
    add_column :todos, :recurrence_until, :date
    add_reference :todos, :series, foreign_key: { to_table: :todos }

    add_index :todos, :recurrence_role
  end
end
