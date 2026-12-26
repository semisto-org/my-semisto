require "test_helper"
require "aws-sdk-s3"

class FileBackupTest < ActiveSupport::TestCase
  # A bucket in memory, with the interface of FileBackup::Bucket.
  class MemoryBucket
    attr_reader :files

    def initialize = @files = {}
    def sizes = @files.transform_values(&:bytesize)
    def upload(key, path) = @files[key] = File.binread(path)
    def download(key, path) = File.binwrite(path, @files.fetch(key))
    def delete(key) = @files.delete(key)
  end

  setup do
    # The files of the other tests' fixtures would count as missing here.
    ActiveStorage::Attachment.delete_all
    ActiveStorage::VariantRecord.delete_all
    ActiveStorage::Blob.delete_all
    @bucket = MemoryBucket.new
  end

  def blob(content = "plan")
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(content), filename: "plan.txt", content_type: "text/plain")
  end

  def run_backup(now: Time.current, **options) = FileBackup.new(bucket: @bucket, **options).run(now:)

  test "sends only the files the backup does not hold yet" do
    blob("first")
    assert_equal 1, run_backup.copied

    second = blob("second")
    result = run_backup
    assert_equal [ 1, 1 ], [ result.copied, result.already_there ]
    assert_equal "second", @bucket.files[second.key]
  end

  test "sends again a copy cut short" do
    file = blob("complete")
    @bucket.files[file.key] = "comp"
    assert_equal 1, run_backup.copied
    assert_equal "complete", @bucket.files[file.key]
  end

  test "reports a file missing at the source, and still copies the others" do
    lost = blob("lost")
    kept = blob("kept")
    lost.service.delete(lost.key)

    result = run_backup
    assert_equal [ lost.id ], result.missing
    assert_equal [ kept.key ], @bucket.files.keys
  end

  test "a file that cannot be sent does not stop the others" do
    refused = blob("refused")
    kept = blob("kept")
    @bucket.define_singleton_method(:upload) { |key, path| key == refused.key ? raise(IOError, "bucket refused") : super(key, path) }

    result = run_backup
    assert_equal [ refused.key ], result.failed.keys
    assert_equal [ kept.key ], @bucket.files.keys
    assert_match "1 failed (1 x IOError: bucket refused)", result.to_s
  end

  test "keeps a deleted file for the retention period, then erases it" do
    kept = blob("kept")
    deleted = blob("deleted")
    run_backup
    deleted.purge

    first_night = Time.current
    run_backup(now: first_night)
    run_backup(now: first_night + FileBackup::RETENTION - 1.minute)
    assert @bucket.files.key?(deleted.key)

    result = run_backup(now: first_night + FileBackup::RETENTION + 1.minute)
    assert_equal 1, result.erased
    assert_equal [ kept.key ], @bucket.files.keys
    assert_not BackupOrphan.exists?
  end

  test "forgets an orphan whose record comes back" do
    file = blob
    @bucket.files[file.key] = "plan"
    BackupOrphan.create!(key: file.key, first_seen_at: 1.year.ago)

    run_backup
    assert @bucket.files.key?(file.key)
    assert_not BackupOrphan.exists?
  end

  test "erases nothing when most of the backup has no record" do
    blob
    3.times { |i| @bucket.files["unknown#{i}"] = "x" }
    BackupOrphan.create!(key: "unknown0", first_seen_at: 1.year.ago)

    error = assert_raises(RuntimeError) { run_backup(alarm_floor: 1) }
    assert_match "Nothing erased", error.message
    assert_equal 4, @bucket.files.size
  end

  test "restore brings back the lost files and leaves the others alone" do
    lost = blob("lost")
    blob("kept")
    run_backup
    lost.service.delete(lost.key)

    result = FileBackup.new(bucket: @bucket).restore
    assert_equal [ 1, 1 ], [ result.copied, result.already_there ]
    assert_equal "lost", lost.download
  end

  test "restore reports a file the backup does not hold" do
    lost = blob
    lost.service.delete(lost.key)
    assert_equal [ lost.id ], FileBackup.new(bucket: @bucket).restore.missing
  end

  test "check reads the copies back and spots a damaged one" do
    good = blob("good")
    bad = blob("bad!")
    run_backup
    assert_equal 2, FileBackup.new(bucket: @bucket).check.copied

    @bucket.files[bad.key] = "BAD!"
    result = FileBackup.new(bucket: @bucket).check
    assert_equal 1, result.copied
    assert_equal [ bad.key ], result.failed.keys
    assert_equal "good", good.download
  end

  test "the bucket only lists and touches its own folder" do
    client = Aws::S3::Client.new(stub_responses: true, region: "us-east-1")
    prefix = FileBackup::Bucket::PREFIX
    client.stub_responses(:list_objects_v2, contents: [ { key: "#{prefix}abc", size: 4 } ])
    bucket = FileBackup::Bucket.new(name: "backup", client:)

    assert_equal({ "abc" => 4 }, bucket.sizes)
    bucket.delete("abc")
    listing, deletion = client.api_requests
    assert_equal prefix, listing[:params][:prefix]
    assert_equal "#{prefix}abc", deletion[:params][:key]
  end
end
