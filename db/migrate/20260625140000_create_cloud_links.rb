# ISC-157 — "Or link to files from…" : a cloud link is an item in Docs & Files that
# points to a file held in an external service (Google Drive, Dropbox, …). It is a
# delegated_type recordable like Document/Upload, so it inherits the whole spine
# (comments, boosts, trash, move/copy, public link, change log) for free.
class CreateCloudLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :cloud_links do |t|
      t.string :url, null: false
      t.string :service       # optional label of the originating service ("Google Drive", "External Service", …)
      t.text :notes

      t.timestamps
    end
  end
end
