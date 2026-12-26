# The off-server copy of every uploaded file (Active Storage). FileBackupJob runs it each
# night: only the files the backup does not hold yet, or holds incomplete, are sent.
#
# A file deleted from the app stays in the backup for RETENTION, so that any database backup
# still kept (30 days) can be restored with its files. The clock starts the first night the
# file is seen without a blob (BackupOrphan).
#
# `restore` brings back the files missing from the app's storage, after a loss of the server.
class FileBackup
  RETENTION = 35.days

  # Beyond this share of the backup without a blob (and more than a handful of files), the
  # database looks wrong (empty, or an old restore): nothing is erased and the run fails.
  MAX_ORPHAN_SHARE = 0.25
  ORPHAN_ALARM_FLOOR = 100

  REQUIRED_SETTINGS = %w[BACKUP_S3_ENDPOINT BACKUP_S3_BUCKET BACKUP_S3_ACCESS_KEY_ID BACKUP_S3_SECRET_ACCESS_KEY].freeze

  Result = Struct.new(:copied, :already_there, :erased, :missing, :failed, keyword_init: true) do
    def self.start = new(copied: 0, already_there: 0, erased: 0, missing: [], failed: {})

    def to_s
      text = "#{copied} copied, #{already_there} already there, #{erased} erased, " \
             "#{missing.size} missing at the source, #{failed.size} failed"
      causes = failed.values.tally.sort_by { |_cause, count| -count }.first(3)
      causes.any? ? "#{text} (#{causes.map { |cause, count| "#{count} x #{cause}" }.join(', ')})" : text
    end
  end

  def self.configured? = REQUIRED_SETTINGS.all? { |name| ENV[name].present? }

  def initialize(bucket: Bucket.from_env, alarm_floor: ORPHAN_ALARM_FLOOR)
    @bucket = bucket
    @alarm_floor = alarm_floor
  end

  def run(now: Time.current)
    result = Result.start
    sizes = @bucket.sizes
    ActiveStorage::Blob.find_each { |blob| back_up(blob, sizes, result) }
    erase_old_orphans(sizes.keys, result, now)
    result
  end

  # Brings back every file the app's storage no longer holds.
  def restore
    result = Result.start
    sizes = @bucket.sizes
    ActiveStorage::Blob.find_each do |blob|
      attempt(blob.key, result) do
        if blob.service.exist?(blob.key)
          result.already_there += 1
        elsif sizes.key?(blob.key)
          fetch(blob) { |file| blob.service.upload(blob.key, file, checksum: blob.checksum) }
          result.copied += 1
        else
          result.missing << blob.id
        end
      end
    end
    result
  end

  # Downloads some copies, picked at random, and checks them against their checksum. Proves
  # that the backup can be read back, without touching the app's files.
  def check(sample: 20)
    result = Result.start
    ActiveStorage::Blob.where(key: @bucket.sizes.keys).order(Arel.sql("RANDOM()")).limit(sample).each do |blob|
      attempt(blob.key, result) do
        fetch(blob) { result.copied += 1 }
      end
    end
    result
  end

  private

  def back_up(blob, sizes, result)
    attempt(blob.key, result) do
      if sizes[blob.key] == blob.byte_size
        result.already_there += 1
      elsif blob.service.exist?(blob.key)
        blob.open { |file| @bucket.upload(blob.key, file.path) }
        result.copied += 1
      else
        result.missing << blob.id
      end
    end
  end

  def fetch(blob)
    Tempfile.create("file_backup", binmode: true) do |file|
      @bucket.download(blob.key, file.path)
      if blob.checksum.present? && OpenSSL::Digest::MD5.file(file.path).base64digest != blob.checksum
        raise ActiveStorage::IntegrityError, "the copy differs from the original"
      end

      File.open(file.path, "rb") { |copy| yield copy }
    end
  end

  def erase_old_orphans(keys, result, now)
    orphans = keys - ActiveStorage::Blob.pluck(:key)
    if orphans.size > @alarm_floor && orphans.size > keys.size * MAX_ORPHAN_SHARE
      raise "#{orphans.size} of #{keys.size} backup files have no blob: is this the right database? Nothing erased."
    end

    BackupOrphan.where.not(key: orphans).delete_all
    BackupOrphan.insert_all(orphans.map { |key| { key:, first_seen_at: now } }) if orphans.any?
    BackupOrphan.where(first_seen_at: ..(now - RETENTION)).find_each do |orphan|
      attempt(orphan.key, result) do
        @bucket.delete(orphan.key)
        orphan.destroy!
        result.erased += 1
      end
    end
  end

  # One file that fails does not stop the others.
  def attempt(key, result)
    yield
  rescue StandardError => e
    result.failed[key] = "#{e.class}: #{e.message}".first(200)
    Rails.logger.error("[file_backup] #{key}: #{result.failed[key]}")
  end
end
