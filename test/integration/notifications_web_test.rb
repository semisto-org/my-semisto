require "test_helper"

class NotificationsWebTest < ActionDispatch::IntegrationTest
  setup do
    @one = users(:one)
    @two = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @one)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @one)
    @message = Recording.compose!(bucket: @project, creator: @one, parent: board.root_recording, recordable: Message.new, title: "Sujet")
  end

  test "a mention creates a notification for the mentioned user, shown in Hey!" do
    # @two comments mentioning @one
    @message.comment!(creator: @two, body: "<div>@one regarde ça</div>", mentioned: [ @one ])
    assert Notification.where(recipient: @one, kind: "mention").exists?

    sign_in_as @one
    post switch_hub_path(@hub)
    assert_equal 1, Notification.where(recipient: @one, read_at: nil).count

    # L'historique est en React : l'adresse v1 y mène, et l'API en rend les lignes.
    get notifications_path
    assert_redirected_to "/app/notifications/historique"
    get "/api/v1/my/notifications/history"
    assert_response :success
    assert_match "mentionné", response.body

    post read_all_notifications_path
    assert_equal 0, Notification.where(recipient: @one, read_at: nil).count
  end
end
