# frozen_string_literal: true

require "test_helper"

# La section « Discussions » du collectif : un tableau de messages hors projet,
# ouvert à tous les membres actifs, où un message peut être restreint à des
# groupes, et où l'on range des messages venus des projets.
class ApiMyHubMessagesTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @admin = users(:one) # admin du hub
    @membre = users(:two)
  end

  def liste(user = @membre, **params)
    get "/api/v1/my/hub_messages", params: params, headers: auth(user)
    assert_response :success
    JSON.parse(response.body)["hub_messages"]
  end

  def publier(user = @admin, **attrs)
    post "/api/v1/my/hub_messages", params: { title: "Bienvenue", body: "<p>Bonjour</p>" }.merge(attrs), headers: auth(user), as: :json
    assert_response :created, response.body
    JSON.parse(response.body).dig("message", "id")
  end

  def bureau
    @bureau ||= Group.create!(hub: @hub, name: "Bureau").tap { |g| GroupMembership.create!(group: g, user: @admin) }
  end

  test "an active member opens the section, with the hub categories plus Veille and the monthly news" do
    corps = liste
    assert corps.dig("projet", "collectif")
    assert_equal "Discussions", corps.dig("projet", "name")
    assert_equal "Discussions", corps.dig("tableau", "title")
    assert_equal false, corps["admin"]
    noms = corps["categories"].map { _1["label"] }
    assert(noms.any? { _1.include?("Veille") })
    assert(noms.any? { _1.include?(MySemisto::NouvellesDuMois.categorie) })
    assert_equal "Library", Library.find_by!(hub: @hub).message_board_recording.bucket_type
  end

  test "a member who left is refused" do
    @membre.member.member_enrollments.find_by!(hub: @hub).update!(left_on: Date.current - 1, leave_reason: "demission")
    get "/api/v1/my/hub_messages", headers: auth(@membre)
    assert_response :forbidden
  end

  test "any active member posts, and every active member is notified" do
    assert_difference -> { Notification.where(recipient: @admin, kind: "message").count }, 1 do
      publier(@membre)
    end
    assert_equal [ "Bienvenue" ], liste(@admin)["messages"].map { _1["title"] }
  end

  test "the composer has no notify choice, no draft and no voice note" do
    get "/api/v1/my/hub_messages/new", headers: auth(@membre)
    assert_response :success
    composeur = JSON.parse(response.body)["hub_message_composer"]
    assert_nil composeur["subscribers"]
    assert composeur["groupes"].is_a?(Array)
    # « Nouvelles du mois » n'est proposée qu'aux admins.
    assert(composeur["categories"].none? { _1["news"] })
  end

  test "a message restricted to a group is closed to others, everywhere" do
    id = publier(@admin, title: "Budget du bureau", group_ids: [ bureau.id ])
    assert_equal 0, Notification.where(recipient: @membre, recording_id: id).count

    assert_empty liste(@membre)["messages"]
    get "/api/v1/my/hub_messages/#{id}", headers: auth(@membre)
    assert_response :not_found
    assert_not Recording.visible_to(@membre, @hub).exists?(id: id)
    assert_not Recording.openable_by(@membre, @hub).exists?(id: id)

    ligne = liste(@admin)["messages"].first
    assert_equal [ "Bureau" ], ligne["groupes"].map { _1["name"] }
    get "/api/v1/my/hub_messages/#{id}", headers: auth(@admin)
    assert_response :success
    assert_equal [ "Bureau" ], JSON.parse(response.body).dig("hub_message", "message", "groupes").map { _1["name"] }
  end

  test "comments of a restricted message stay closed too" do
    id = publier(@admin, group_ids: [ bureau.id ])
    post "/api/v1/recordings/#{id}/comments", params: { body: "<p>Vu</p>" }, headers: auth(@admin), as: :json
    assert_response :created
    commentaire = Recording.where(parent_id: id, recordable_type: "Comment").first
    assert_not Recording.visible_to(@membre, @hub).exists?(id: commentaire.id)
  end

  test "widening the audience notifies the newcomers once; narrowing unsubscribes the leavers" do
    id = publier(@admin, group_ids: [ bureau.id ])
    assert_difference -> { Notification.where(recipient: @membre, recording_id: id).count }, 1 do
      patch "/api/v1/my/hub_messages/#{id}", params: { group_ids: [] }, headers: auth(@admin), as: :json
      assert_response :success
    end
    assert Recording.find(id).subscribed?(@membre)

    patch "/api/v1/my/hub_messages/#{id}", params: { group_ids: [ bureau.id ] }, headers: auth(@admin), as: :json
    assert_response :success
    assert_not Recording.find(id).subscribed?(@membre)
    assert_equal 0, Notification.where(recipient: @membre, recording_id: id).count
  end

  test "only the author or an admin edits; only admins pin" do
    id = publier(@admin)
    patch "/api/v1/my/hub_messages/#{id}", params: { title: "Changé" }, headers: auth(@membre), as: :json
    assert_response :forbidden

    post "/api/v1/my/hub_messages/#{id}/pin", headers: auth(@membre)
    assert_response :forbidden
    post "/api/v1/my/hub_messages/#{id}/pin", headers: auth(@admin)
    assert_response :no_content
    assert liste(@membre)["messages"].first["epingle"]
  end

  test "readers: seen by and not yet seen, for everyone" do
    id = publier(@admin)
    get "/api/v1/my/hub_messages/#{id}", headers: auth(@membre)
    corps = JSON.parse(response.body)["hub_message"]
    assert corps["lecteurs"]["pas_vus"].is_a?(Array)
  end

  test "the monthly news is admins only and never restricted" do
    news = MessagesDuCollectif.categories(Library.ensure_for!(@hub, creator: @admin)).find { MySemisto::NouvellesDuMois.categorie?(_1) }
    post "/api/v1/my/hub_messages", params: { title: "Nouvelles", body: "<p>x</p>", category_id: news.id }, headers: auth(@membre), as: :json
    assert_response :forbidden

    post "/api/v1/my/hub_messages", params: { title: "Nouvelles", body: "<p>x</p>", category_id: news.id, group_ids: [ bureau.id ] },
                                    headers: auth(@admin), as: :json
    assert_response :unprocessable_content
    assert_equal "news_must_be_public", JSON.parse(response.body).dig("error", "code")

    id = publier(@admin, title: "Nouvelles de décembre", category_id: news.id)
    assert MySemisto::NouvellesDuMois.nouvelle?(Recording.find(id))
    assert_equal id, MySemisto::NouvellesDuMois.pour(@membre.member)&.id
  end

  test "moving project messages keeps comments and readers, and the old link points to the new place" do
    projet = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @admin, access: "invite_only")
    projet.project_memberships.create!(user: @admin)
    board = projet.install_tool!(kind: "message_board", name: "Messages", creator: @admin).root_recording
    MessageCategory.seed_defaults!(projet)
    categorie = MessageCategory.where(bucket: projet).first
    m1 = Message.post!(board, creator: @admin, title: "Un", body: "<p>1</p>", category_id: categorie.id, notify: "none")
    m2 = Message.post!(board, creator: @admin, title: "Deux", body: "<p>2</p>", notify: "none")
    m1.mark_read!(@admin) if m1.respond_to?(:mark_read!)

    post "/api/v1/my/hub_messages/import", params: { recording_ids: [ m1.id, m2.id ] }, headers: auth(@admin), as: :json
    assert_response :success, response.body
    assert_equal %w[Library Library], [ m1.reload.bucket_type, m2.reload.bucket_type ]
    assert_equal categorie.name, m1.recordable.reload.message_category.name
    assert_equal "Library", m1.recordable.message_category.bucket_type
    assert_equal %w[Deux Un], liste(@membre)["messages"].map { _1["title"] }

    get "/api/v1/my/projects/#{projet.id}/messages/#{m1.id}", headers: auth(@admin)
    assert_response :not_found
    assert_equal "moved_to_hub_messages", JSON.parse(response.body).dig("error", "code")
    assert_equal m1.id, JSON.parse(response.body).dig("error", "hub_message_id")
  end

  test "a member who cannot write in the project cannot move its messages" do
    projet = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @admin, access: "invite_only")
    projet.project_memberships.create!(user: @admin)
    board = projet.install_tool!(kind: "message_board", name: "Messages", creator: @admin).root_recording
    m = Message.post!(board, creator: @admin, title: "Secret", body: "<p>s</p>", notify: "none")
    post "/api/v1/my/hub_messages/import", params: { recording_ids: [ m.id ] }, headers: auth(@membre), as: :json
    assert_includes [ 403, 404 ], response.status
    assert_equal "Project", m.reload.bucket_type
  end

  private

  def auth(user)
    token = ApiToken.create!(user: user, hub: @hub, name: "test-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s, "Accept" => "application/json" }
  end
end
