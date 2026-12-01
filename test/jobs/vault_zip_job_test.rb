require "test_helper"
require "zip"

# ISC-158 / #250 — VaultZipJob construit l'archive du coffre (récursif), ignore les
# blobs absents du disque sans crash, et notifie le demandeur.
class VaultZipJobTest < ActiveJob::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
  end

  def compose(recordable, title, parent: @vault)
    Recording.compose!(bucket: @project, creator: @user, parent: parent, recordable: recordable, title: title)
  end

  def attach_sample(upload, filename)
    upload.file.attach(io: File.open(Rails.root.join("test/fixtures/files/sample.txt")),
      filename: filename, content_type: "text/plain")
  end

  def zip_entry_names(attachment)
    names = []
    attachment.open do |file|
      Zip::File.open(file.path) { |zip| zip.each { |entry| names << entry.name.dup.force_encoding("UTF-8") } }
    end
    names
  end

  test "builds a zip with documents (HTML), uploads and recursive subfolders" do
    doc = compose(Document.new, "Charte")
    doc.recordable.update!(body: "<p>Les règles</p>")
    up = compose(Upload.new, "libre.txt")
    attach_sample(up.recordable, "libre.txt")
    sub = compose(Vault.new, "Archives")
    subup = compose(Upload.new, "vieux.txt", parent: sub)
    attach_sample(subup.recordable, "vieux.txt")

    VaultZipJob.perform_now(vault_recording_id: @vault.id, user_id: @user.id)

    @vault.reload
    assert @vault.recordable.archive.attached?, "l'archive est attachée au coffre"
    names = zip_entry_names(@vault.recordable.archive)
    assert_includes names, "Charte.html"
    assert_includes names, "libre.txt"
    assert_includes names, "Archives/vieux.txt", "les sous-dossiers sont récursifs"
  end

  test "skips an upload whose blob is missing on disk, without crashing" do
    up = compose(Upload.new, "fantome.txt")
    attach_sample(up.recordable, "fantome.txt")
    blob = up.recordable.file.blob
    blob.service.delete(blob.key) # le fichier disparaît du disque, le record reste

    assert_nothing_raised do
      VaultZipJob.perform_now(vault_recording_id: @vault.id, user_id: @user.id)
    end
    @vault.reload
    assert @vault.recordable.archive.attached?
    assert_not_includes zip_entry_names(@vault.recordable.archive), "fantome.txt"
  end

  test "de-duplicates colliding entry names" do
    2.times { compose(Document.new, "Même titre") }

    VaultZipJob.perform_now(vault_recording_id: @vault.id, user_id: @user.id)

    names = zip_entry_names(@vault.reload.recordable.archive)
    assert_includes names, "Même titre.html"
    assert_includes names, "Même titre (1).html"
  end

  test "notifies the requesting user that the archive is ready" do
    compose(Document.new, "Note")
    assert_difference -> { Notification.where(recipient: @user, kind: "vault_archive").count }, 1 do
      VaultZipJob.perform_now(vault_recording_id: @vault.id, user_id: @user.id)
    end
  end

  test "replaces a previous archive rather than piling up blobs" do
    compose(Document.new, "Note")
    VaultZipJob.perform_now(vault_recording_id: @vault.id, user_id: @user.id)
    first_key = @vault.reload.recordable.archive.blob.key

    VaultZipJob.perform_now(vault_recording_id: @vault.id, user_id: @user.id)
    assert_not_equal first_key, @vault.reload.recordable.archive.blob.key
  end
end
