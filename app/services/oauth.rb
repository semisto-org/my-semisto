# La connexion OAuth 2.1 du serveur MCP (cf. `McpController`, `Oauth::Client`).
module Oauth
  # Un seul scope annoncé : le jeton délivré porte les droits RÉELS de la
  # personne, intersectés à chaque requête (`ApiToken#scope?`). Découper ici
  # en sous-scopes promettrait une finesse que la garde ne tient pas.
  SCOPE = "terranova".freeze
end
