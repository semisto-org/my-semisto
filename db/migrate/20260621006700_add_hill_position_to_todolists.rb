class AddHillPositionToTodolists < ActiveRecord::Migration[8.1]
  def change
    add_column :todolists, :hill_position, :integer
  end
end
