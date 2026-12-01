class CreateTimesheets < ActiveRecord::Migration[8.1]
  def change
    create_table :timesheets do |t|
      t.references :user, null: false, foreign_key: true
      t.date :worked_on, null: false
      t.decimal :hours, precision: 5, scale: 2, null: false
      t.boolean :billable, null: false, default: true
      t.integer :rate_cents
      t.string :phase
      t.text :description

      t.timestamps
    end
  end
end
