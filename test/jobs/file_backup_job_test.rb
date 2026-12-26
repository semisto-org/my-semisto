require "test_helper"

class FileBackupJobTest < ActiveJob::TestCase
  # Replaces a class method for the block.
  def swap(object, name, implementation)
    original = object.method(name)
    object.define_singleton_method(name, &implementation)
    yield
  ensure
    object.define_singleton_method(name, original)
  end

  # The statuses sent to Sentry while the job runs with this outcome.
  def check_ins(failed: {}, error: nil, configured: true)
    backup = Object.new
    backup.define_singleton_method(:run) do
      raise error if error

      FileBackup::Result.start.tap { |result| result.failed.merge!(failed) }
    end
    statuses = []
    capture = ->(_slug, status, **options) { statuses << [ status, options[:check_in_id] ]; "check-in" }
    swap(FileBackup, :configured?, -> { configured }) do
      swap(FileBackup, :new, ->(*) { backup }) do
        swap(Sentry, :capture_check_in, capture) do
          FileBackupJob.new.perform
        rescue RuntimeError
          statuses << :raised
        end
      end
    end
    statuses
  end

  test "a finished backup checks in" do
    assert_equal [ [ :in_progress, nil ], [ :ok, "check-in" ] ], check_ins
  end

  test "a file that could not be copied fails the job" do
    assert_equal [ [ :in_progress, nil ], [ :error, "check-in" ], :raised ], check_ins(failed: { "key" => "refused" })
  end

  test "a crash is reported and raised" do
    assert_equal [ [ :in_progress, nil ], [ :error, "check-in" ], :raised ], check_ins(error: RuntimeError.new("bucket gone"))
  end

  test "does nothing until the backup is configured" do
    assert_empty check_ins(configured: false)
  end
end
