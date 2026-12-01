class CreateCheckinOptouts < ActiveRecord::Migration[8.1]
  def change
    create_table :checkin_optouts do |t|
      # The Recording wrapping the Question this person opts out of being asked.
      t.references :question_recording, null: false, foreign_key: { to_table: :recordings }
      t.references :user, null: false, foreign_key: true

      t.timestamps
    end

    add_index :checkin_optouts, [ :question_recording_id, :user_id ], unique: true,
              name: "index_checkin_optouts_unique"
  end
end
