require "test_helper"

class HillChartSnapshotTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "P", kind: "design", creator: @user)
    @set = @project.install_tool!(kind: "todoset", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @set, recordable: Todolist.new, title: "L")
  end

  test "a snapshot is a recordable wrapped in a Recording (spine)" do
    snapshot = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                                  recordable: HillChartSnapshot.new(positions: { @list.id.to_s => 50 }))
    assert_equal "HillChartSnapshot", snapshot.recordable_type
    assert_equal @set, snapshot.parent
    assert_equal @project, snapshot.bucket
    assert_includes Recording::RECORDABLE_TYPES, "HillChartSnapshot"
  end

  test "positions store integer positions keyed by todolist recording id" do
    snapshot = HillChartSnapshot.new(positions: { @list.id.to_s => 73 })
    assert_equal 73, snapshot.position_for(@list.id)
  end

  test "the note is a shared ActionText field (ISC-145)" do
    snapshot = Recording.compose!(bucket: @project, creator: @user, parent: @set, recordable: HillChartSnapshot.new(positions: {}))
    snapshot.recordable.update!(note: "Une note riche")
    assert_equal "Une note riche", snapshot.recordable.reload.note.to_plain_text
  end

  test "a snapshot inherits the comment spine (Discuss)" do
    snapshot = Recording.compose!(bucket: @project, creator: @user, parent: @set, recordable: HillChartSnapshot.new(positions: {}))
    assert_difference -> { snapshot.comments.count }, 1 do
      snapshot.comment!(creator: @user, body: "<div>hi</div>")
    end
  end
end
