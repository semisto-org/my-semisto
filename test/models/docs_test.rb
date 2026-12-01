require "test_helper"

class DocsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @project = Project.create!(hub: @hub, name: "P", kind: "circle", creator: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  test "create a document in the vault" do
    doc = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "Charte")
    doc.recordable.update!(body: "<div>Les règles</div>")
    assert_equal "Document", doc.recordable_type
    assert_includes @vault.children.map(&:recordable_type), "Document"
  end

  test "attach a file to an upload" do
    up = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Upload.new(caption: "Plan"), title: "plan.txt")
    up.recordable.file.attach(io: StringIO.new("hello"), filename: "plan.txt", content_type: "text/plain")
    assert up.recordable.file.attached?
  end
end
