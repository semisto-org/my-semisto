# « Mes tâches » — le rappel personnel (Michael, 2026-10-27 : « ou qu'on veut
# juste comme reminder »). Une ligne à soi, dans un hub, sans projet.
class CreatePersonalReminders < ActiveRecord::Migration[8.1]
  def change
    create_table :personal_reminders do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.string :title, null: false
      t.date :due_on
      t.datetime :completed_at
      t.timestamps
    end
    add_index :personal_reminders, %i[user_id hub_id completed_at], name: "index_personal_reminders_on_owner_and_state"
  end
end
