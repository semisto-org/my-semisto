class CreateMessageBoards < ActiveRecord::Migration[8.1]
  def change
    create_table :message_boards do |t|
      t.timestamps
    end
  end
end
