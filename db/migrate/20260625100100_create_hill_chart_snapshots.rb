class CreateHillChartSnapshots < ActiveRecord::Migration[8.1]
  def change
    # ISC-141 — each manual "Update" of the Hill Chart records a timestamped
    # snapshot of every tracked list's position. The snapshot is a recordable
    # (wrapped in a Recording, parented to the Todoset) so it inherits the spine:
    # Discuss = comments, notify = subscriptions, the note = shared ActionText
    # (ISC-145). positions maps "<todolist_recording_id>" => Integer(0..100).
    create_table :hill_chart_snapshots do |t|
      t.jsonb :positions, null: false, default: {}
      t.timestamps
    end
  end
end
