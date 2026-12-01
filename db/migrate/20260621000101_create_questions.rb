class CreateQuestions < ActiveRecord::Migration[8.1]
  def change
    create_table :questions do |t|
      t.string :frequency, null: false, default: "weekly"
      t.boolean :paused, null: false, default: false

      t.timestamps
    end
  end
end
