# LE POINT D'ENTRÉE MCP — `POST /mcp`, transport « Streamable HTTP » sans état.
#
# L'authentification est celle de l'API : un `ApiToken` en `Authorization:
# Bearer`. Il naît soit à la main (Mon compte → Jetons API), soit par la
# connexion OAuth qu'ouvre un client comme Claude (`Oauth::*`) — dans les deux
# cas, c'est un jeton PERSONNEL, révocable depuis la même page, et qui ne donne
# jamais plus que son porteur (`ApiToken#scope?`).
#
# Sans jeton valable : 401 avec `WWW-Authenticate … resource_metadata=…`, ce qui
# est le signal par lequel un client MCP découvre où se connecter (RFC 9728).
class McpController < ActionController::API
  before_action :authenticate!

  def create
    payload = JSON.parse(request.raw_post)
  rescue JSON::ParserError
    render json: Mcp::Server.parse_error, status: :bad_request
  else
    server = Mcp::Server.new(token: @raw_token, base_url: request.base_url, remote_ip: request.remote_ip)
    response_body = server.handle(payload)
    if response_body.nil?
      head :accepted
    else
      render json: response_body
    end
  end

  # Pas de flux serveur → client : le transport l'autorise (405 sur GET), et un
  # serveur sans état n'a pas de session à fermer sur DELETE.
  def stream = head(:method_not_allowed, allow: "POST")
  def destroy = head(:method_not_allowed, allow: "POST")

  private

  def authenticate!
    @raw_token = request.authorization.to_s[/\ABearer (.+)\z/, 1]
    return if ApiToken.authenticate(@raw_token)

    response.headers["WWW-Authenticate"] =
      %(Bearer realm="terranova", resource_metadata="#{request.base_url}/.well-known/oauth-protected-resource")
    render json: { "jsonrpc" => "2.0", "id" => nil,
                   "error" => { "code" => -32_001, "message" => "Authentification requise" } },
           status: :unauthorized
  end
end
