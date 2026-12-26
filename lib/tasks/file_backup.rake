# The off-server copy of the uploaded files (FileBackup, docs/file-backup.md).
namespace :file_backup do
  report = lambda do |label, result|
    puts "#{label}: #{result}"
    exit 1 if result.failed.any?
  end

  task settings: :environment do
    missing = FileBackup::REQUIRED_SETTINGS.select { |name| ENV[name].blank? }
    abort "Not configured, missing: #{missing.join(', ')}" if missing.any?
  end

  desc "Copy to the backup the files it does not hold yet (what FileBackupJob does every night)"
  task run: :settings do
    report.call("backup", FileBackup.new.run)
  end

  desc "Read back some copies picked at random and compare them with their checksum: SAMPLE=20"
  task check: :settings do
    report.call("check", FileBackup.new.check(sample: ENV.fetch("SAMPLE", 20).to_i))
  end

  desc "Bring back from the backup the files missing from the app's storage (nothing is overwritten)"
  task restore: :settings do
    report.call("restore", FileBackup.new.restore)
  end
end
