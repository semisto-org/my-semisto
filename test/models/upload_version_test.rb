require "test_helper"

# ISC-150/151 — Upload size limits (5 GB standalone / 10 GB inside a Document) and the
# "Replace with a new version" history. We never upload real gigabytes: a small blob is
# attached, then its recorded byte_size is forced to simulate a large file, so the
# validation logic is exercised deterministically and fast.
class UploadVersionTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @project = Project.create!(hub: @hub, name: "P", kind: "circle", creator: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  # A standalone upload (dropped directly into the Vault).
  def standalone_upload
    Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                       recordable: Upload.new(caption: "Plan"), title: "plan.txt").recordable
  end

  # An upload that is attached *inside* a Document (its parent is a Document).
  def document_upload
    doc = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                             recordable: Document.new, title: "Charte")
    Recording.compose!(bucket: @project, creator: @user, parent: doc,
                       recordable: Upload.new(caption: "Annexe"), title: "annexe.txt").recordable
  end

  def attach_blob(upload, byte_size:, filename: "f.txt")
    upload.file.attach(io: StringIO.new("x"), filename: filename, content_type: "text/plain")
    upload.file.blob.update_column(:byte_size, byte_size)
    upload.file.blob.reload
    upload
  end

  # ---- size limits (ISC-150) ----

  test "a standalone upload accepts a file up to 5 GB" do
    up = attach_blob(standalone_upload, byte_size: Upload::STANDALONE_MAX_BYTES)
    assert up.valid?, up.errors.full_messages.to_sentence
    assert_equal Upload::STANDALONE_MAX_BYTES, up.max_file_bytes
  end

  test "a standalone upload rejects a file larger than 5 GB" do
    up = attach_blob(standalone_upload, byte_size: Upload::STANDALONE_MAX_BYTES + 1)
    assert_not up.valid?, "a 5GB+ standalone file must be rejected"
    assert up.errors[:file].present?
  end

  test "an upload attached inside a Document accepts up to 10 GB" do
    up = document_upload
    assert up.attached_to_document?, "parent is a Document"
    assert_equal Upload::DOCUMENT_MAX_BYTES, up.max_file_bytes
    attach_blob(up, byte_size: Upload::DOCUMENT_MAX_BYTES)
    assert up.valid?, up.errors.full_messages.to_sentence
  end

  test "an upload inside a Document still rejects beyond 10 GB" do
    up = attach_blob(document_upload, byte_size: Upload::DOCUMENT_MAX_BYTES + 1)
    assert_not up.valid?, "a 10GB+ file must be rejected even inside a Document"
    assert up.errors[:file].present?
  end

  test "a standalone upload rejects a file between 5 and 10 GB (not a Document)" do
    up = attach_blob(standalone_upload, byte_size: 7.gigabytes)
    assert_not up.attached_to_document?
    assert_not up.valid?, "7GB is over the 5GB standalone cap"
  end

  # ---- replace_with! / version history (ISC-151) ----

  test "replace_with! archives the current blob as an UploadVersion and swaps in the new one" do
    up = standalone_upload
    up.file.attach(io: StringIO.new("v1"), filename: "rapport-v1.txt", content_type: "text/plain")
    original_blob = up.file.blob

    new_blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("v2 content"), filename: "rapport-v2.txt", content_type: "text/plain"
    )

    assert_difference -> { up.upload_versions.count }, 1 do
      up.replace_with!(new_blob, author: @user)
    end

    version = up.upload_versions.first
    assert_equal "rapport-v1.txt", version.filename
    assert_equal @user, version.author
    assert version.file.attached?, "the archived version keeps the previous blob"
    assert_equal original_blob.id, version.file.blob.id

    assert_equal "rapport-v2.txt", up.reload.file.filename.to_s
  end

  test "replace_with! on an upload with no file yet just attaches without creating a version" do
    up = standalone_upload
    new_blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("first"), filename: "premier.txt", content_type: "text/plain"
    )
    assert_no_difference -> { up.upload_versions.count } do
      up.replace_with!(new_blob, author: @user)
    end
    assert_equal "premier.txt", up.reload.file.filename.to_s
  end

  test "successive replacements stack versions newest-first" do
    up = standalone_upload
    up.file.attach(io: StringIO.new("v1"), filename: "v1.txt", content_type: "text/plain")

    b2 = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("v2"), filename: "v2.txt", content_type: "text/plain")
    up.replace_with!(b2, author: @user)
    b3 = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("v3"), filename: "v3.txt", content_type: "text/plain")
    up.replace_with!(b3, author: @user)

    assert_equal 2, up.upload_versions.count
    # default scope orders created_at: :desc → newest archived version first
    assert_equal "v2.txt", up.upload_versions.first.filename
    assert_equal "v3.txt", up.reload.file.filename.to_s
  end

  test "destroying the upload destroys its version history (dependent: :destroy)" do
    up = standalone_upload
    up.file.attach(io: StringIO.new("v1"), filename: "v1.txt", content_type: "text/plain")
    b2 = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("v2"), filename: "v2.txt", content_type: "text/plain")
    up.replace_with!(b2, author: @user)

    version_id = up.upload_versions.first.id
    up.destroy
    assert_not UploadVersion.exists?(version_id)
  end

  test "an UploadVersion belongs to its upload and author" do
    up = standalone_upload
    up.file.attach(io: StringIO.new("v1"), filename: "v1.txt", content_type: "text/plain")
    up.replace_with!(
      ActiveStorage::Blob.create_and_upload!(io: StringIO.new("v2"), filename: "v2.txt", content_type: "text/plain"),
      author: @user
    )
    version = up.upload_versions.first
    assert_equal up, version.upload
    assert_equal @user, version.author
  end
end
