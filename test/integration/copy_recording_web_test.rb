require "test_helper"

class CopyRecordingWebTest < ActionDispatch::IntegrationTest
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
    @message = Recording.compose!(bucket: @source, creator: @user, parent: board, recordable: Message.new, title: "À copier")
    @message.recordable.update!(body: "<div>contenu</div>")
  end

  test "copy a message to another project leaves the original in place" do
    assert_difference -> { Recording.where(recordable_type: "Message").count }, 1 do
      patch copy_recording_path(@message), params: { target_project_id: @target.id }
    end
    assert_equal @source.id, @message.reload.bucket_id, "original stays put"
    copy = Recording.where(recordable_type: "Message").order(:created_at).last
    assert_equal @target.id, copy.bucket_id
    assert_equal "À copier", copy.title
  end
end
