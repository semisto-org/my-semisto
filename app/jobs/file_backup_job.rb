# Every night (config/recurring.yml), copies the new files to the off-server backup
# (FileBackup). Does nothing until the BACKUP_S3_* variables are set.
#
# Each run checks in with the Sentry Crons monitor `my-semisto-file-backup`, which alerts when
# a day goes by without a finished backup: a run cut by a deploy, a stopped worker, or the
# settings gone. A file that could not be copied fails the job; the others are copied anyway.
class FileBackupJob < ApplicationJob
  queue_as :default

  MONITOR = "my-semisto-file-backup".freeze

  def perform
    return unless FileBackup.configured?

    check_in_id = check_in(:in_progress)
    result = FileBackup.new.run
    Rails.logger.info("[file_backup] #{result}")
    raise "File backup: #{result}" if result.failed.any?

    check_in(:ok, check_in_id:)
  rescue StandardError
    check_in(:error, check_in_id:) if check_in_id
    raise
  end

  private

  # The first copy can run for hours, hence the long max_runtime (minutes).
  def check_in(status, **options)
    config = Sentry::Cron::MonitorConfig.from_interval(1, :day, checkin_margin: 120, max_runtime: 360)
    Sentry.capture_check_in(MONITOR, status, monitor_config: config, **options)
  end
end
