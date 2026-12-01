require "test_helper"

# ISC-157 — a CloudLink ("Or link to files from…") is a standard recordable: it lives in
# a Vault, carries its origin URL/service, and inherits the shared spine (comments, trash,
# public link, change log) without re-implementing any of it.
class CloudLinkTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  def compose_cloud_link(url: "https://drive.google.com/file/d/abc", service: "google_drive", notes: nil, title: nil)
    Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                       recordable: CloudLink.new(url: url, service: service, notes: notes),
                       title: title || url)
  end

  test "url is required" do
    link = CloudLink.new(service: "google_drive")
    assert_not link.valid?, "a cloud link without a URL must be rejected"
    assert_includes link.errors[:url], I18n.t("errors.messages.blank", default: "can't be blank")
  end

  test "a valid cloud link persists with its url, service and notes" do
    link = CloudLink.create!(url: "https://www.dropbox.com/s/xyz", service: "dropbox", notes: "Le PDF final")
    assert link.persisted?
    assert_equal "https://www.dropbox.com/s/xyz", link.url
    assert_equal "dropbox", link.service
    assert_equal "Le PDF final", link.notes.to_plain_text
  end

  test "service and notes are optional — only the url is mandatory" do
    link = CloudLink.new(url: "https://example.com/file")
    assert link.valid?, "service and notes are optional"
  end

  test "is a recordable: it gets a Recording wrapper, lives in its Vault, inherits bucket/parent" do
    recording = compose_cloud_link
    assert_equal "CloudLink", recording.recordable_type
    assert_equal @project, recording.bucket
    assert_equal @vault, recording.parent
    assert_equal @project, recording.recordable.bucket
    assert_equal @vault, recording.recordable.parent
  end

  test "CloudLink is a registered recordable type (spine, search and API by construction)" do
    assert_includes Recording::RECORDABLE_TYPES, "CloudLink"
  end

  test "inherits the spine: it can be commented on and trashed without bespoke code" do
    recording = compose_cloud_link
    comment = recording.comment!(creator: @user, body: "<div>Lien vérifié</div>")
    assert_equal "Comment", comment.recordable_type
    assert_equal 1, recording.comments.count

    recording.trash!
    assert_equal "trashed", recording.reload.status
    assert_not_includes Recording.active, recording
  end

  test "destroying the recording destroys the cloud link (dependent: :destroy via spine)" do
    recording = compose_cloud_link
    cloud_link_id = recording.recordable.id
    recording.destroy
    assert_not CloudLink.exists?(cloud_link_id)
  end
end
