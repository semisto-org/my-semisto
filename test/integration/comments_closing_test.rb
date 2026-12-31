require "test_helper"

# On ne clôt plus les commentaires (Michael, 2026-12-15) : plus de geste à l'écran,
# plus de route, et un fil clos avant cette date accepte de nouveau les commentaires.
class CommentsClosingTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
  def thread
    @thread ||= begin
      session = session_academy!(hub: @hub, user: @user)
      table = session.install_tool!(kind: "message_board", name: "Messages", creator: @user).root_recording
      Recording.compose!(bucket: session, creator: @user, parent: table,
                         recordable: Message.new(body: "<div>Point météo</div>"), title: "Point météo")
    end
  end

  test "aucune route ne clôt ni ne rouvre un fil" do
    paths = Rails.application.routes.routes.map { |r| r.path.spec.to_s }
    assert_empty paths.grep(/(close|reopen)_comments/)
  end

  test "un fil clos autrefois montre son composeur et accepte un commentaire" do
    thread.update_columns(comments_closed_at: 1.month.ago)

    get message_path(thread)
    assert_response :success
    assert_select "[data-testid=comment-form]", 1
    assert_select "[data-testid=comment-form] [data-testid=voice-recorder]", 1

    assert_difference -> { thread.comments.count }, 1 do
      post message_comments_path(thread), params: { comment: { body: "On reprend." } }
    end
  end

  test "sous un document, pas de note vocale" do
    vault = thread.bucket.install_tool!(kind: "vault", name: "Documents", creator: @user).root_recording
    document = Recording.compose!(bucket: thread.bucket, creator: @user, parent: vault,
                                  recordable: Document.new(body: "<div>Plan</div>"), title: "Plan")
    get document_path(document)
    assert_response :success
    assert_select "[data-testid=comment-form]", 1
    assert_select "[data-testid=comment-form] [data-testid=voice-recorder]", 0
  end
end
