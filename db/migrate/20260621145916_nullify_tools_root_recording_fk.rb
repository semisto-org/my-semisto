class NullifyToolsRootRecordingFk < ActiveRecord::Migration[8.1]
  # The tools -> recordings FK defaulted to RESTRICT, so destroying a project
  # (which cascades its recordings) blew up on any tool still pointing at its
  # root_recording. tools.root_recording_id is already optional, so NULLIFY on
  # delete lets the cascade proceed cleanly. Reachable once the 30-day trash
  # purge / hub deletion land.
  def up
    remove_foreign_key :tools, column: :root_recording_id
    add_foreign_key :tools, :recordings, column: :root_recording_id, on_delete: :nullify
  end

  def down
    remove_foreign_key :tools, column: :root_recording_id
    add_foreign_key :tools, :recordings, column: :root_recording_id
  end
end
