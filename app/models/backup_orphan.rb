# A file of the backup that no blob refers to any more (see FileBackup#erase_old_orphans).
class BackupOrphan < ApplicationRecord
  validates :key, :first_seen_at, presence: true
end
