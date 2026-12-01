require "test_helper"

class MoveRecordingWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @source = Project.create!(hub: @hub, name: "Source", kind: "circle", creator: @user)
    @source.project_memberships.create!(user: @user)
    @target = Project.create!(hub: @hub, name: "Destination", kind: "circle", creator: @user)
    @target.project_memberships.create!(user: @user)
    board = @source.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @source, creator: @user, parent: board, recordable: Message.new, title: "À déplacer")
    @message.comment!(creator: @user, body: "<div>un commentaire</div>")
  end

  test "move a message (and its comments) to another project" do
    patch move_recording_path(@message), params: { target_project_id: @target.id }
    assert_equal @target.id, @message.reload.bucket_id
    # the comment subtree moved too
    assert @message.children.all? { |c| c.bucket_id == @target.id }
    # target now has a message board containing the message
    assert_equal "message_board", @message.parent.recordable_type.underscore
  end
end
