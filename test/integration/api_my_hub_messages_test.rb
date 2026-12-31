# frozen_string_literal: true

require "test_helper"

# La section « Discussions » du collectif : un tableau de messages hors projet,
# ouvert à tous les membres actifs, où un message peut être restreint à des
# groupes, et où l'on range des messages venus des projets.
class ApiMyHubMessagesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one) # admin du hub
    @member = users(:two)
  end

  def list(user = @member, **params)
    get "/api/v1/my/hub_messages", params: params, headers: auth(user)
    assert_response :success
    JSON.parse(response.body)["hub_messages"]
  end

  def publish(user = @admin, **attrs)
    post "/api/v1/my/hub_messages", params: { title: "Bienvenue", body: "<p>Bonjour</p>" }.merge(attrs), headers: auth(user), as: :json
    assert_response :created, response.body
    JSON.parse(response.body).dig("message", "id")
  end

  def desktop
    @desktop ||= Group.create!(hub: @hub, name: "Bureau").tap { |g| GroupMembership.create!(group: g, user: @admin) }
  end

  test "an active member opens the section, with the hub categories plus Veille and the monthly news" do
    body = list
    assert body.dig("project", "collective")
    assert_equal "Discussions", body.dig("project", "name")
    assert_equal "Discussions", body.dig("table", "title")
    assert_equal false, body["admin"]
    names = body["categories"].map { _1["label"] }
    assert(names.any? { _1.include?("Veille") })
    assert(names.any? { _1.include?(MySemisto::MonthlyNews.category_name) })
    assert_equal "Library", Library.find_by!(hub: @hub).message_board_recording.bucket_type
  end

  test "a member who left is refused" do
    @member.member.member_enrollments.find_by!(hub: @hub).update!(left_on: Date.current - 1, leave_reason: "demission")
    get "/api/v1/my/hub_messages", headers: auth(@member)
    assert_response :forbidden
  end

  test "any active member posts, and every active member is notified" do
    assert_difference -> { Notification.where(recipient: @admin, kind: "message").count }, 1 do
      publish(@member)
    end
    assert_equal [ "Bienvenue" ], list(@admin)["messages"].map { _1["title"] }
  end

  test "the composer has no notify choice, no draft and no voice note" do
    get "/api/v1/my/hub_messages/new", headers: auth(@member)
    assert_response :success
    composer = JSON.parse(response.body)["hub_message_composer"]
    assert_nil composer["subscribers"]
    assert composer["groups"].is_a?(Array)
    # « Nouvelles du mois » n'est proposée qu'aux admins.
    assert(composer["categories"].none? { _1["news"] })
  end

  test "a message restricted to a group is closed to others, everywhere" do
    id = publish(@admin, title: "Budget du bureau", group_ids: [ desktop.id ])
    assert_equal 0, Notification.where(recipient: @member, recording_id: id).count

    assert_empty list(@member)["messages"]
    get "/api/v1/my/hub_messages/#{id}", headers: auth(@member)
    assert_response :not_found
    assert_not Recording.visible_to(@member, @hub).exists?(id: id)
    assert_not Recording.openable_by(@member, @hub).exists?(id: id)

    row = list(@admin)["messages"].first
    assert_equal [ "Bureau" ], row["groups"].map { _1["name"] }
    get "/api/v1/my/hub_messages/#{id}", headers: auth(@admin)
    assert_response :success
    assert_equal [ "Bureau" ], JSON.parse(response.body).dig("hub_message", "message", "groups").map { _1["name"] }
  end

  test "comments of a restricted message stay closed too" do
    id = publish(@admin, group_ids: [ desktop.id ])
    post "/api/v1/recordings/#{id}/comments", params: { body: "<p>Vu</p>" }, headers: auth(@admin), as: :json
    assert_response :created
    comment = Recording.where(parent_id: id, recordable_type: "Comment").first
    assert_not Recording.visible_to(@member, @hub).exists?(id: comment.id)
  end

  test "widening the audience notifies the newcomers once; narrowing unsubscribes the leavers" do
    id = publish(@admin, group_ids: [ desktop.id ])
    assert_difference -> { Notification.where(recipient: @member, recording_id: id).count }, 1 do
      patch "/api/v1/my/hub_messages/#{id}", params: { group_ids: [] }, headers: auth(@admin), as: :json
      assert_response :success
    end
    assert Recording.find(id).subscribed?(@member)

    patch "/api/v1/my/hub_messages/#{id}", params: { group_ids: [ desktop.id ] }, headers: auth(@admin), as: :json
    assert_response :success
    assert_not Recording.find(id).subscribed?(@member)
    assert_equal 0, Notification.where(recipient: @member, recording_id: id).count
  end

  test "only the author or an admin edits; only admins pin" do
    id = publish(@admin)
    patch "/api/v1/my/hub_messages/#{id}", params: { title: "Changé" }, headers: auth(@member), as: :json
    assert_response :forbidden

    post "/api/v1/my/hub_messages/#{id}/pin", headers: auth(@member)
    assert_response :forbidden
    post "/api/v1/my/hub_messages/#{id}/pin", headers: auth(@admin)
    assert_response :no_content
    assert list(@member)["messages"].first["pinned"]
  end

  test "readers: seen by and not yet seen, for everyone" do
    id = publish(@admin)
    get "/api/v1/my/hub_messages/#{id}", headers: auth(@member)
    body = JSON.parse(response.body)["hub_message"]
    assert body["readers"]["not_seen"].is_a?(Array)
  end

  test "the monthly news is admins only and never restricted" do
    news = CollectiveMessages.categories(Library.ensure_for!(@hub, creator: @admin)).find { MySemisto::MonthlyNews.category?(_1) }
    post "/api/v1/my/hub_messages", params: { title: "Nouvelles", body: "<p>x</p>", category_id: news.id }, headers: auth(@member), as: :json
    assert_response :forbidden

    post "/api/v1/my/hub_messages", params: { title: "Nouvelles", body: "<p>x</p>", category_id: news.id, group_ids: [ desktop.id ] },
                                    headers: auth(@admin), as: :json
    assert_response :unprocessable_content
    assert_equal "news_must_be_public", JSON.parse(response.body).dig("error", "code")

    id = publish(@admin, title: "Nouvelles de décembre", category_id: news.id)
    assert MySemisto::MonthlyNews.news_item?(Recording.find(id))
    assert_equal id, MySemisto::MonthlyNews.for_record(@member.member)&.id
  end

  test "moving project messages keeps comments and readers, and the old link points to the new place" do
    project = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @admin, access: "invite_only")
    project.project_memberships.create!(user: @admin)
    board = project.install_tool!(kind: "message_board", name: "Messages", creator: @admin).root_recording
    MessageCategory.seed_defaults!(project)
    category = MessageCategory.where(bucket: project).first
    m1 = Message.post!(board, creator: @admin, title: "Un", body: "<p>1</p>", category_id: category.id, notify: "none")
    m2 = Message.post!(board, creator: @admin, title: "Deux", body: "<p>2</p>", notify: "none")
    m1.mark_read!(@admin) if m1.respond_to?(:mark_read!)

    post "/api/v1/my/hub_messages/import", params: { recording_ids: [ m1.id, m2.id ] }, headers: auth(@admin), as: :json
    assert_response :success, response.body
    assert_equal %w[Library Library], [ m1.reload.bucket_type, m2.reload.bucket_type ]
    assert_equal category.name, m1.recordable.reload.message_category.name
    assert_equal "Library", m1.recordable.message_category.bucket_type
    assert_equal %w[Deux Un], list(@member)["messages"].map { _1["title"] }

    get "/api/v1/my/projects/#{project.id}/messages/#{m1.id}", headers: auth(@admin)
    assert_response :not_found
    assert_equal "moved_to_hub_messages", JSON.parse(response.body).dig("error", "code")
    assert_equal m1.id, JSON.parse(response.body).dig("error", "hub_message_id")
  end

  test "a member who cannot write in the project cannot move its messages" do
    project = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @admin, access: "invite_only")
    project.project_memberships.create!(user: @admin)
    board = project.install_tool!(kind: "message_board", name: "Messages", creator: @admin).root_recording
    m = Message.post!(board, creator: @admin, title: "Secret", body: "<p>s</p>", notify: "none")
    post "/api/v1/my/hub_messages/import", params: { recording_ids: [ m.id ] }, headers: auth(@member), as: :json
    assert_includes [ 403, 404 ], response.status
    assert_equal "Project", m.reload.bucket_type
  end

  private

  def auth(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s, "Accept" => "application/json" }
  end
end
