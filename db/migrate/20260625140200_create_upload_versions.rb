# ISC-151 — "Replace with a new version" / "See all versions" for a file. Each replace
# snapshots the previous blob as an UploadVersion so the history is browsable. The live
# file stays on the Upload's `file` attachment; versions hold the superseded blobs.
class CreateUploadVersions < ActiveRecord::Migration[8.1]
  def change
    create_table :upload_versions do |t|
      t.references :upload, null: false, foreign_key: true
      t.references :author, null: false, foreign_key: { to_table: :users }
      t.string :filename

      t.timestamps
    end
  end
end
