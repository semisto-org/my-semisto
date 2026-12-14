require "test_helper"

class ReadsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    @project = Project.create!(hub: @hub, name: "Session IT", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: users(:two), parent: @board, recordable: Message.new, title: "Nouveau")
  end

  test "a message is unread until opened, then marked read" do
    assert_not @message.read_by?(@user)

    get message_path(@message)
    assert_response :success
    assert @message.reload.read_by?(@user)
  end

  # 1096 — « Copier le lien » sur le message (parité Basecamp, réutilise le controller clipboard).
  test "la page message expose un bouton Copier le lien avec l'URL du message" do
    get message_path(@message)
    assert_response :success
    assert_select "[data-testid=copy-link][data-controller~=clipboard]", 1
    assert_select "[data-testid=copy-link-btn]", 1
    # la source clipboard porte l'URL absolue du message
    assert_select "[data-clipboard-target=source][value=?]", message_url(@message)
  end
end
