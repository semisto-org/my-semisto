require "test_helper"

class SubscriptionsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    @project = Project.create!(hub: @hub, name: "Session IT", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    @message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Sujet")
  end

  test "toggle subscription on a recording" do
    assert_difference -> { Subscription.where(subscribable: @message).count }, 1 do
      post subscriptions_path(recording_id: @message.id)
    end
    assert @message.subscribed?(@user)

    assert_difference -> { Subscription.where(subscribable: @message).count }, -1 do
      post subscriptions_path(recording_id: @message.id)
    end
    assert_not @message.reload.subscribed?(@user)
  end

  # 1085 — la liste des souscripteurs se déploie depuis le compteur (parité Basecamp).
  test "la page message expose la liste des souscripteurs avec leurs noms" do
    @project.project_memberships.create!(user: users(:two))
    @message.subscribe!(@user)
    @message.subscribe!(users(:two))

    get message_path(@message)
    assert_response :success
    assert_select "[data-testid=subscribers]", 1
    assert_select "[data-testid=subscriber]", 2
    assert_match @user.display_name, response.body
    assert_match users(:two).display_name, response.body
  end
end
