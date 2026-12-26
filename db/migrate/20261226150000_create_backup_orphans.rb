# Files the backup still holds although the app deleted them, with the night they were first
# seen without a blob: FileBackup erases them once FileBackup::RETENTION has passed.
class CreateBackupOrphans < ActiveRecord::Migration[8.1]
  def change
    create_table :backup_orphans do |t|
      t.string :key, null: false
      t.datetime :first_seen_at, null: false
    end
    add_index :backup_orphans, :key, unique: true
  end
end
