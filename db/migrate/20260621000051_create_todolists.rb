class CreateTodolists < ActiveRecord::Migration[8.1]
  def change
    create_table :todolists do |t|
      t.timestamps
    end
  end
end
