class CreateRecordingReferences < ActiveRecord::Migration[8.1]
  def change
    create_table :recording_references do |t|
      # ISC-46 — source recording mentions/links target recording in its body.
      t.references :source_recording, null: false, foreign_key: { to_table: :recordings }
      t.references :target_recording, null: false, foreign_key: { to_table: :recordings }

      t.timestamps
    end
    add_index :recording_references, [ :source_recording_id, :target_recording_id ], unique: true, name: "index_recording_refs_unique"
  end
end
