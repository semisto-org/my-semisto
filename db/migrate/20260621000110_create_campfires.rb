class CreateCampfires < ActiveRecord::Migration[8.1]
  def change
    create_table :campfires do |t|
      t.timestamps
    end
  end
end
