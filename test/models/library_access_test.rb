# frozen_string_literal: true

require "test_helper"

class LibraryAccessTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @other_one = users(:two)
    @library = Library.ensure_for!(@hub, creator: @admin)
  end

  test "ensure_for! creates one library and a root vault per hub" do
    assert_predicate @library, :persisted?
    assert_equal @hub, @library.hub
    assert_equal "Vault", @library.root_recording.recordable_type
    assert_equal "Library", @library.root_recording.bucket_type
    assert_equal @library, @library.root_recording.bucket

    assert_no_difference "Library.count" do
      assert_equal @library, Library.ensure_for!(@hub, creator: @admin)
    end
  end

  test "a library recording is not a project" do
    folder = Recording.compose!(
      bucket: @library, creator: @admin, parent: @library.root_recording,
      recordable: Vault.new, title: "Statuts"
    )
    assert_instance_of Library, folder.bucket
    assert_not_kind_of Project, folder.bucket
  end

  test "membre actif with open enrollment can access; left member cannot" do
    assert LibraryAccess.active_member?(@admin, @hub)
    assert LibraryAccess.can_see_folder?(@admin, @library.root_recording)

    enrollment = @admin.member.member_enrollments.find_by!(hub: @hub)
    enrollment.update!(left_on: Date.current - 1, leave_reason: "demission")
    assert_not LibraryAccess.active_member?(@admin, @hub)
    assert_not LibraryAccess.can_see_folder?(@admin, @library.root_recording)
  end

  test "folder restricted to a group hides content from others" do
    group = Group.create!(hub: @hub, name: "Bureau")
    folder = Recording.compose!(
      bucket: @library, creator: @admin, parent: @library.root_recording,
      recordable: Vault.new, title: "Confidentiel"
    )
    VaultGroupGrant.create!(recording: folder, group: group)
    GroupMembership.create!(group: group, user: @admin)

    assert LibraryAccess.can_see_folder?(@admin, folder)
    assert_not LibraryAccess.can_see_folder?(@other_one, folder)

    file = Recording.compose!(
      bucket: @library, creator: @admin, parent: folder,
      recordable: Upload.new, title: "secret.pdf"
    )
    assert LibraryAccess.can_see?(@admin, file)
    assert_not LibraryAccess.can_see?(@other_one, file)
  end

  test "child folder cannot reopen a restricted parent" do
    group = Group.create!(hub: @hub, name: "CA")
    GroupMembership.create!(group: group, user: @admin)
    parent = Recording.compose!(
      bucket: @library, creator: @admin, parent: @library.root_recording,
      recordable: Vault.new, title: "Parent restreint"
    )
    VaultGroupGrant.create!(recording: parent, group: group)
    child = Recording.compose!(
      bucket: @library, creator: @admin, parent: parent,
      recordable: Vault.new, title: "Enfant ouvert"
    )

    assert_not LibraryAccess.can_see_folder?(@other_one, child)
  end

  test "Recording.in_hub includes library recordings" do
    assert_includes Recording.in_hub(@hub), @library.root_recording
  end

  test "move_to_library! detaches a vault subtree from the project" do
    project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @admin)
    project.project_memberships.create!(user: @admin)
    vault = project.install_tool!(kind: "vault", name: "Docs", creator: @admin).root_recording
    folder = Recording.compose!(bucket: project, creator: @admin, parent: vault, recordable: Vault.new, title: "Plans")
    doc = Document.post!(folder, creator: @admin, title: "Coupe", body: "<p>A</p>", notify: "none")
    comment = Recording.compose!(
      bucket: project, creator: @admin, parent: doc,
      recordable: Comment.new, title: "ok"
    )

    assert folder.movable_to_library?
    folder.move_to_library!(@library.root_recording, actor: @admin)

    [ folder, doc, comment ].each(&:reload)
    assert_equal "Library", folder.bucket_type
    assert_equal @library.id, folder.bucket_id
    assert_equal @library.root_recording_id, folder.parent_id
    assert_equal "Library", doc.bucket_type
    assert_equal folder.id, doc.parent_id
    assert_equal "Library", comment.bucket_type
    assert_equal @library.id, comment.bucket_id
    assert_not_equal project.id, folder.bucket_id
  end

  test "vault tool root itself is not movable to library" do
    project = Project.create!(hub: @hub, name: "Atelier", kind: "circle", creator: @admin)
    project.project_memberships.create!(user: @admin)
    vault = project.install_tool!(kind: "vault", name: "Docs", creator: @admin).root_recording
    assert_not vault.movable_to_library?
  end
end
