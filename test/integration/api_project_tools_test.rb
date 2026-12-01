require "test_helper"

# L'outillage d'un projet ne se posait qu'à sa création. Un projet né d'un import
# — ou d'un outil qu'on quitte — restait sans To-dos et sans Tableau de messages,
# et rien de ce qu'on voulait y déposer n'avait de conteneur. C'était un geste
# d'écran, donc pas un geste d'agent.
class ApiProjectToolsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)        # admin du hub wallonie (fixture)
    @member = users(:two)
    @hub = hubs(:wallonie)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "test", scopes: %w[projecto])
    @auth = { "Authorization" => "Bearer #{@token.raw_token}" }

    # Le cas réel : un design importé qui n'a reçu qu'un coffre.
    @project = Project.create!(hub: @hub, name: "Les Griants", kind: "design", creator: @user)
    @project.install_tool!(kind: "vault", creator: @user)
  end

  def tool_body = response.parsed_body.fetch("tool")

  # ── Installer ce qui manquait ──────────────────────────────────────────────

  test "installs a missing tool and returns its root recording" do
    assert_difference -> { @project.tools.count }, 1 do
      post "/api/v1/projects/#{@project.id}/tools", params: { kind: "todoset" }, headers: @auth
    end
    assert_response :created
    assert_equal "todoset", tool_body["kind"]
    assert tool_body["root_recording_id"].present?, "sans racine, rien ne peut s'y déposer"
    assert_equal "Todoset", Recording.find(tool_body["root_recording_id"]).recordable_type
  end

  test "the installed tool can immediately host a recording" do
    post "/api/v1/projects/#{@project.id}/tools", params: { kind: "todoset" }, headers: @auth
    todoset_root = tool_body["root_recording_id"]

    post "/api/v1/recordings",
         params: { type: "Todolist", project_id: @project.id, parent_id: todoset_root, title: "3. Design" },
         headers: @auth
    assert_response :created
  end

  test "accepts a custom name" do
    post "/api/v1/projects/#{@project.id}/tools",
         params: { kind: "message_board", name: "Annonces" }, headers: @auth
    assert_response :created
    assert_equal "Annonces", tool_body["name"]
  end

  # ── Rejouer ne double pas ──────────────────────────────────────────────────

  test "re-installing the same kind returns the existing tool instead of stacking a second" do
    post "/api/v1/projects/#{@project.id}/tools", params: { kind: "todoset" }, headers: @auth
    assert_response :created
    first_id = tool_body["id"]

    assert_no_difference -> { @project.tools.count } do
      post "/api/v1/projects/#{@project.id}/tools", params: { kind: "todoset" }, headers: @auth
    end
    assert_response :ok
    assert_equal first_id, tool_body["id"]
  end

  test "external links stack, because having several is the normal case" do
    assert_difference -> { @project.tools.count }, 2 do
      post "/api/v1/projects/#{@project.id}/tools",
           params: { kind: "external_link", name: "Google Photos", url: "https://photos.app.goo.gl/x" }, headers: @auth
      post "/api/v1/projects/#{@project.id}/tools",
           params: { kind: "external_link", name: "Budget", url: "https://docs.google.com/y" }, headers: @auth
    end
    assert_response :created
  end

  # ── Les portes ─────────────────────────────────────────────────────────────

  test "refuses a kind the app does not let anyone install" do
    assert_no_difference -> { @project.tools.count } do
      post "/api/v1/projects/#{@project.id}/tools", params: { kind: "palette" }, headers: @auth
    end
    assert_response :unprocessable_content
    assert_equal "tool_not_installable", response.parsed_body.dig("error", "code")
  end

  test "refuses an unknown kind" do
    post "/api/v1/projects/#{@project.id}/tools", params: { kind: "teleporteur" }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "tool_not_installable", response.parsed_body.dig("error", "code")
  end

  test "refuses an external link with no url — a tile that leads nowhere" do
    post "/api/v1/projects/#{@project.id}/tools", params: { kind: "external_link" }, headers: @auth
    assert_response :unprocessable_content
    assert_equal "url_required", response.parsed_body.dig("error", "code")
  end

  test "requires the projecto scope" do
    planto = ApiToken.create!(user: @user, hub: @hub, name: "planto", scopes: %w[planto])
    post "/api/v1/projects/#{@project.id}/tools", params: { kind: "todoset" },
         headers: { "Authorization" => "Bearer #{planto.raw_token}" }
    assert_response :forbidden
  end

  test "a project of another hub is invisible, not forbidden" do
    other = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "design", creator: @user)
    post "/api/v1/projects/#{other.id}/tools", params: { kind: "todoset" }, headers: @auth
    assert_response :not_found
  end

  test "a non-member without hub admin cannot equip someone else's invite_only project" do
    @project.update!(access: "invite_only")
    @project.project_memberships.find_or_create_by!(user: @user)
    member_token = ApiToken.create!(user: @member, hub: @hub, name: "m", scopes: %w[projecto])

    post "/api/v1/projects/#{@project.id}/tools", params: { kind: "todoset" },
         headers: { "Authorization" => "Bearer #{member_token.raw_token}" }
    assert_includes [ 403, 404 ], response.status
    assert_not @project.tools.exists?(kind: "todoset")
  end

  # ── OpenAPI ────────────────────────────────────────────────────────────────

  test "the endpoint is published in the OpenAPI spec" do
    spec = OpenapiGenerator.call
    assert spec["paths"].key?("/projects/{project_id}/tools")
    assert spec["paths"]["/projects/{project_id}/tools"].key?("post")
  end
end
