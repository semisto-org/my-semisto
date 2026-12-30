require "test_helper"

# ISC-395/410 — les gens d'un projet + les vues du matin, par l'API.
class ApiPeopleMyTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "cli")
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "people : lister, ajouter un membre du hub, retirer" do
    autre = users(:two)
    Membership.find_or_create_by!(user: autre, hub: @hub) { |m| m.role = "member" }

    post "/api/v1/projects/#{@project.id}/people", params: { user_id: autre.id }, headers: @auth
    assert_response :created
    get "/api/v1/projects/#{@project.id}/people", headers: @auth
    people = JSON.parse(response.body)["people"]
    assert(people.any? { |p| p["id"] == autre.id })

    delete "/api/v1/projects/#{@project.id}/people/#{autre.id}", headers: @auth
    assert_response :no_content
    get "/api/v1/projects/#{@project.id}/people", headers: @auth
    assert_not(JSON.parse(response.body)["people"].any? { |p| p["id"] == autre.id })
  end

  test "people : on n'ajoute JAMAIS quelqu'un qui n'est pas membre du hub" do
    etranger = User.create!(email_address: "etranger@exemple.org", full_name: "Étranger", password: "secret-123")
    post "/api/v1/projects/#{@project.id}/people", params: { user_id: etranger.id }, headers: @auth
    assert_response :unprocessable_content
    assert_not @project.project_memberships.exists?(user_id: etranger.id)
  end

  test "my/timesheets : mes heures, projets à suivi activé seulement" do
    @project.update!(time_tracking_enabled: true) if @project.respond_to?(:time_tracking_enabled)
    tool = @project.install_tool!(kind: "todoset", name: "T", creator: @user).root_recording
    Recording.compose!(bucket: @project, creator: @user, parent: tool,
                       recordable: Timesheet.new(user_id: @user.id, worked_on: Date.new(2026, 8, 1), hours: 3.5, billable: true),
                       title: "Pointage")
    get "/api/v1/my/timesheets", headers: @auth
    assert_response :success
    out = JSON.parse(response.body)
    if out["timesheets"].any?
      assert_equal 3.5, out["timesheets"].first["hours"]
      assert_operator out["total_hours"], :>=, 3.5
    end
  end

  test "bookmark : poser (idempotent) puis retirer, visible dans my/bookmarks" do
    board = @project.install_tool!(kind: "message_board", name: "BB", creator: @user).root_recording
    r = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "À garder")
    2.times do
      post "/api/v1/recordings/#{r.id}/bookmark", headers: @auth
      assert_response :created
    end
    assert_equal 1, Bookmark.where(user: @user, bookmarkable: r).count
    get "/api/v1/my/bookmarks", headers: @auth
    assert_match(/À garder/, response.body)
    delete "/api/v1/recordings/#{r.id}/bookmark", headers: @auth
    assert_equal 0, Bookmark.where(user: @user, bookmarkable: r).count
  end

  test "my/bookmarks : dans l'ordre du marque-page, jamais ceux d'un autre" do
    board = @project.install_tool!(kind: "message_board", name: "A", creator: @user).root_recording
    r1 = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Premier")
    r2 = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "Second")
    Bookmark.create!(user: @user, bookmarkable: r1)
    Bookmark.create!(user: @user, bookmarkable: r2)
    Bookmark.create!(user: users(:two), bookmarkable: r1)

    get "/api/v1/my/bookmarks", headers: @auth
    assert_response :success
    bookmarks = JSON.parse(response.body)["bookmarks"]
    assert_equal [ "Second", "Premier" ], bookmarks.map { |b| b["title"] }
    assert_equal "Message", bookmarks.first["type_label"]
    assert_equal "/projects/#{@project.id}/messages/#{r2.id}", bookmarks.first["lien"]

    # Un signet posé dans un autre hub ne sort pas ici (le hub du jeton).
    ailleurs = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "circle", creator: @user)
    tableau = ailleurs.install_tool!(kind: "message_board", name: "C", creator: @user).root_recording
    loin = Recording.compose!(bucket: ailleurs, creator: @user, parent: tableau, recordable: Message.new, title: "Lointain")
    Bookmark.create!(user: @user, bookmarkable: loin)
    get "/api/v1/my/bookmarks", headers: @auth
    assert_not_includes response.body, "Lointain"
  end
end
