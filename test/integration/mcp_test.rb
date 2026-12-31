require "test_helper"

# LE SERVEUR MCP : un client (Claude…) parle JSON-RPC à `/mcp`, et chaque outil
# rejoue l'API privée AVEC LE JETON DE LA PERSONNE. Ce que ces tests gardent,
# c'est la promesse centrale : par le MCP, on ne fait ni plus ni moins que par
# l'API — mêmes données visibles, mêmes écritures, mêmes refus.
class McpTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @token = ApiToken.create!(user: @user, hub: @hub, name: "claude")
    @project = Project.create!(hub: @hub, name: "Forêt de Bossimé", kind: "circle", creator: @user, access: "all_access")
    @project.project_memberships.create!(user: @user)
  end

  test "sans jeton : 401 et l'adresse où se connecter (RFC 9728)" do
    rpc("initialize", {}, token: nil)
    assert_response :unauthorized
    assert_match %r{resource_metadata="http://www\.example\.com/\.well-known/oauth-protected-resource"},
                 response.headers["WWW-Authenticate"]
  end

  test "un jeton révoqué ferme le MCP comme l'API" do
    @token.revoke!
    rpc("tools/list")
    assert_response :unauthorized
  end

  test "initialize annonce les outils et la version demandée" do
    result = rpc("initialize", { "protocolVersion" => "2025-06-18", "capabilities" => {},
                                 "clientInfo" => { "name" => "test", "version" => "1" } })
    assert_equal "2025-06-18", result["protocolVersion"]
    assert_equal "terranova", result.dig("serverInfo", "name")
    assert result.dig("capabilities", "tools")
    assert_match "api_write", result["instructions"]
  end

  test "une version inconnue reçoit la plus récente" do
    result = rpc("initialize", { "protocolVersion" => "1999-01-01" })
    assert_equal Mcp::Server::PROTOCOL_VERSIONS.first, result["protocolVersion"]
  end

  test "une notification ne reçoit rien (202)" do
    post "/mcp", params: { jsonrpc: "2.0", method: "notifications/initialized" }.to_json, headers: headers
    assert_response :accepted
    assert_empty response.body
  end

  test "un JSON illisible : erreur de parse JSON-RPC" do
    post "/mcp", params: "{pas du json", headers: headers
    assert_response :bad_request
    assert_equal(-32_700, JSON.parse(response.body).dig("error", "code"))
  end

  test "GET /mcp : pas de flux, 405" do
    get "/mcp", headers: headers
    assert_response :method_not_allowed
  end

  test "tools/list : lecture et écriture séparées, annotées" do
    tools = rpc("tools/list")["tools"].index_by { |t| t["name"] }
    assert_equal %w[api_read api_write describe_operation list_operations search whoami], tools.keys.sort
    assert tools["api_read"].dig("annotations", "readOnlyHint")
    assert_not tools["api_write"].dig("annotations", "readOnlyHint")
    assert tools["api_write"].dig("annotations", "destructiveHint")
  end

  test "whoami rend l'identité du porteur" do
    text = call_tool("whoami")
    assert_match "HTTP 200", text
    assert_match @user.email_address, text
  end

  test "list_operations et describe_operation lisent la spec générée" do
    assert_match "recordings", call_tool("list_operations")
    assert_match "PATCH /recordings/{id}/assignees", call_tool("list_operations", { "query" => "assignees" })
    described = JSON.parse(call_tool("describe_operation", { "method" => "POST", "path" => "/api/v1/recordings/42/comments" }))
    assert_equal "/recordings/{id}/comments", described["path"]
  end

  test "api_read voit ce que l'API voit" do
    text = call_tool("api_read", { "path" => "/projects" })
    assert_match "HTTP 200", text
    assert_match "Forêt de Bossimé", text
  end

  test "api_write ÉCRIT, au nom du porteur" do
    assert_difference -> { Recording.count }, 1 do
      text = call_tool("api_write", { "method" => "POST", "path" => "/recordings",
                                      "body" => { "type" => "Todoset", "project_id" => @project.id, "title" => "Semis d'automne" } })
      assert_match "HTTP 201", text
    end
    assert_equal @user, Recording.order(:id).last.creator
  end

  test "un projet invite_only d'autrui : absent de mes projets, et fermé à l'écriture" do
    other = users(:two)
    Membership.find_or_create_by!(user: other, hub: @hub) { |m| m.role = "member" }.update_column(:role, "member")
    private = Project.create!(hub: @hub, name: "Jardin secret", kind: "circle", creator: @user, access: "invite_only")
    private.project_memberships.create!(user: @user)
    token = ApiToken.create!(user: other, hub: @hub, name: "claude")

    assert_no_match "Jardin secret", call_tool("api_read", { "path" => "/projects" }, token: token.raw_token)
    assert_no_difference -> { Recording.count } do
      result = rpc("tools/call", { "name" => "api_write", "arguments" => {
                     "method" => "POST", "path" => "/recordings",
                     "body" => { "type" => "Todoset", "project_id" => private.id, "title" => "Intrusion" } } },
                   token: token.raw_token)
      assert result["isError"], "un refus de l'API est une erreur d'outil"
      assert_match(/HTTP 40[34]/, result.dig("content", 0, "text"))
    end
  end

  test "api_write refuse GET, api_read ne sort jamais de /api/v1" do
    assert_match "api_read", call_tool("api_write", { "method" => "GET", "path" => "/projects" })
    result = rpc("tools/call", { "name" => "api_read", "arguments" => { "path" => "/../account" } })
    assert result["isError"]
    assert_match "Chemin refusé", result.dig("content", 0, "text")
  end

  test "un outil inconnu est une erreur JSON-RPC" do
    post "/mcp", params: { jsonrpc: "2.0", id: 9, method: "tools/call", params: { name: "rm_rf" } }.to_json, headers: headers
    assert_equal(-32_602, JSON.parse(response.body).dig("error", "code"))
  end

  private

  def headers(token: @token.raw_token)
    h = { "Content-Type" => "application/json", "Accept" => "application/json, text/event-stream" }
    h["Authorization"] = "Bearer #{token}" if token
    h
  end

  def rpc(method, params = {}, token: @token.raw_token)
    post "/mcp", params: { jsonrpc: "2.0", id: 1, method: method, params: params }.to_json, headers: headers(token: token)
    return nil unless response.successful?
    body = JSON.parse(response.body)
    assert_nil body["error"], "erreur JSON-RPC inattendue : #{body['error'].inspect}"
    body["result"]
  end

  def call_tool(name, arguments = {}, token: @token.raw_token)
    rpc("tools/call", { "name" => name, "arguments" => arguments }, token: token).dig("content", 0, "text")
  end
end
