class CreateCardTables < ActiveRecord::Migration[8.1]
  def change
    create_table :card_tables do |t|
      t.timestamps
    end
  end
end
