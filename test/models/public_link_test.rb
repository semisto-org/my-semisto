require "test_helper"

class PublicLinkTest < ActiveSupport::TestCase
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                    recordable: Document.new, title: "Charte")
    @recording.recordable.update!(body: "<div>Les règles</div>")
  end

  test "token is generated automatically, present, and long enough to be unguessable" do
    link = PublicLink.create!(recording: @recording, creator: @user)
    assert link.token.present?, "token should be auto-generated"
    assert_operator link.token.length, :>=, 24, "token should be at least 24 chars"
  end

  test "token is unique" do
    one = PublicLink.create!(recording: @recording, creator: @user)
    other_recording = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                                          recordable: Document.new, title: "Autre")
    dup = PublicLink.new(recording: other_recording, creator: @user, token: one.token)
    assert_not dup.valid?, "a duplicate token must be rejected"
    assert_includes dup.errors[:token], I18n.t("errors.messages.taken", default: "has already been taken")
  end

  test "two links never share a token (non-guessable / random)" do
    a = PublicLink.create!(recording: @recording, creator: @user)
    b = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "B")
    link_b = PublicLink.create!(recording: b, creator: @user)
    assert_not_equal a.token, link_b.token
  end

  test "active defaults to true" do
    link = PublicLink.create!(recording: @recording, creator: @user)
    assert link.active?, "active should default to true"
  end

  test "include_comments defaults to false and is a boolean" do
    link = PublicLink.create!(recording: @recording, creator: @user)
    assert_equal false, link.include_comments
    link.update!(include_comments: true)
    assert_equal true, link.reload.include_comments
  end

  test "belongs to a recording and a creator" do
    link = PublicLink.create!(recording: @recording, creator: @user)
    assert_equal @recording, link.recording
    assert_equal @user, link.creator
    assert_instance_of User, link.creator
  end

  test "PublicLink.live resolves an active link and ignores inactive/unknown tokens" do
    link = PublicLink.create!(recording: @recording, creator: @user)
    assert_equal link, PublicLink.live(link.token)

    link.deactivate!
    assert_nil PublicLink.live(link.token), "deactivated link must not resolve"
    assert_nil PublicLink.live("does-not-exist"), "unknown token must not resolve"
  end

  test "deactivate! / reactivate! flip the active gate" do
    link = PublicLink.create!(recording: @recording, creator: @user)
    link.deactivate!
    assert_not link.reload.active?
    link.reactivate!
    assert link.reload.active?
  end

  test "visible_comments returns nothing unless include_comments is opted in" do
    link = PublicLink.create!(recording: @recording, creator: @user, include_comments: false)
    @recording.comment!(creator: @user, body: "<div>Salut</div>")
    assert_empty link.visible_comments, "comments hidden when not opted in"

    link.update!(include_comments: true)
    assert_equal 1, link.visible_comments.count, "comments visible when opted in"
  end
end
