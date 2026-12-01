class CreateParticipantLists < ActiveRecord::Migration[8.1]
  def change
    create_table :participant_lists do |t|
      t.timestamps
    end
  end
end
