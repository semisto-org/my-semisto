# NOVA ET TOUTE L'API — les quatre outils qui lui ouvrent Terranova entier.
#
# Les outils de `NovaTools` sont écrits à la main, un par geste : projets,
# tâches, documents, comptes-rendus. Tout le reste (agenda, tableau de messages,
# commentaires, cartes, réunions, timesheets…) lui restait fermé, alors que le
# serveur MCP (#1438) expose déjà l'API privée tout entière à un agent. Ce
# fichier lui donne LE MÊME accès, par le même chemin : le catalogue OpenAPI
# (`Mcp::ApiCatalog`) pour savoir quoi appeler, et `Mcp::ApiClient` pour
# l'appeler dans le processus, à travers les gardes de `/api/v1`.
#
# ── AU NOM DE NOVA, DANS SON HUB, PAS PLUS ───────────────────────────────────
# L'appel porte un jeton ÉPHÉMÈRE émis pour `User.nova` :
#   • rattaché au hub de la conversation, et l'en-tête `X-Hub-Id` est toujours
#     posé ici, jamais pris au modèle — un ping reste dans son hub (ISC-84), et
#     Nova, membre de plusieurs hubs, ne peut pas en viser un autre ;
#   • il PORTE tous les scopes d'interface, mais `ApiToken#scope?` les croise
#     à chaque requête avec les droits réels de Nova : elle atteint exactement
#     les interfaces que l'Adminland lui accorde dans ce hub (retirer un droit
#     ferme la porte à la requête suivante), et `insufficient_scope` partout
#     ailleurs. Jamais `network` (API réseau superadmin, inter-hubs) ;
#   • ce qu'elle écrit lui est attribué (créateur, activité), comme ses autres
#     gestes (ISC-48) ;
#   • révoqué en fin de réponse (`close`), et de toute façon expiré au bout de
#     `TOKEN_TTL` si le processus meurt avant.
class NovaApi
  TOKEN_NAME = "Nova — outils API".freeze
  TOKEN_TTL = 30.minutes
  # Un résultat d'outil repart dans le contexte du modèle à chaque tour suivant :
  # plus serré que le MCP (60 000), où c'est l'agent client qui paie.
  MAX_TEXT = 20_000
  WRITE_METHODS = %w[POST PUT PATCH DELETE].freeze
  NAMES = %w[api_operations api_describe api_read api_write].freeze
  # Not the Mail lens: an email is written by a stranger, and Nova's tools write
  # in the app. What Nova reads there goes through its own door, never this token.
  SCOPES = ([ "projecto" ] + InterfaceGrant::INTERFACES - [ "mail" ]).freeze

  def initialize(hub:, user: User.nova)
    @hub = hub
    @user = user
  end

  def self.handles?(name) = NAMES.include?(name.to_s)

  def definitions(tool_builder)
    t = tool_builder
    path = { type: "string", description: "chemin de l'API relatif à /api/v1, ex. « /schedule_entries » ou « /recordings/42/comments »" }
    query = { type: "object", description: "paramètres de query string (filtres, pagination) — optionnel", additionalProperties: true }
    [
      t.call("api_operations",
             "Catalogue de TOUTE l'API Terranova (agenda, messages, commentaires, cartes, réunions, timesheets, recordings…). " \
             "Sans filtre : les sections. Avec `query` (mots-clés en anglais : schedule, comment, card, meeting…) ou `section` : les opérations. " \
             "Sers-t'en quand aucun de tes autres outils ne couvre la demande.",
             { query: { type: "string", description: "mots-clés, tous requis — optionnel" },
               section: { type: "string", description: "premier segment du chemin, ex. « recordings » — optionnel" } }),
      t.call("api_describe",
             "Détail d'une opération de l'API : paramètres, corps attendu, schémas. À lire avant un api_write.",
             { method: { type: "string", enum: %w[GET POST PUT PATCH DELETE] },
               path: { type: "string", description: "gabarit (« /recordings/{id}/comments ») ou chemin concret" } },
             %w[method path]),
      t.call("api_read",
             "LECTURE (GET) sur l'API Terranova, dans le hub courant, avec tes droits de membre. Rend le statut HTTP et le JSON.",
             { path: path, query: query }, %w[path]),
      t.call("api_write",
             "ÉCRITURE (POST, PUT, PATCH, DELETE) sur l'API Terranova : créer, modifier, commenter, assigner, archiver… " \
             "Le geste t'est attribué et tracé. Lis api_describe d'abord. Ne supprime, n'archive ni ne déplace rien sans " \
             "qu'on te l'ait demandé explicitement. Les corps riches (messages, commentaires, documents) sont en HTML.",
             { method: { type: "string", enum: WRITE_METHODS }, path: path,
               body: { type: "object", description: "corps JSON de la requête", additionalProperties: true },
               query: query },
             %w[method path])
    ]
  end

  def execute(name, input)
    case name.to_s
    when "api_operations" then operations(input)
    when "api_describe" then describe(input)
    when "api_read" then call("GET", input)
    when "api_write" then write(input)
    end
  rescue Mcp::ApiClient::InvalidPath => e
    "Chemin refusé : #{e.message}. Donne un chemin relatif à /api/v1, ex. « /recordings/42 »."
  end

  # Révoque le jeton s'il a été émis. Sans effet sinon : une conversation qui
  # n'a jamais touché l'API n'a jamais créé de jeton.
  def close
    @token&.revoke!
    @token = nil
  rescue StandardError
    nil
  end

  private

  attr_reader :hub, :user

  def operations(input)
    if input[:query].blank? && input[:section].blank?
      lines = catalog.sections.map { |section, count| "- #{section} (#{count})" }
      return "#{catalog.operations.size} opérations, par section :\n#{lines.join("\n")}\n\n" \
             "Filtre avec `query` (mots-clés) ou `section`."
    end

    ops = catalog.search(query: input[:query], section: input[:section])
    return "Aucune opération ne correspond. Essaie d'autres mots-clés (en anglais) ou une section." if ops.empty?

    ops.first(60).map { |op| "#{op.key} — #{op.summary.truncate(Mcp::ApiCatalog::SUMMARY_MAX)}" }
       .unshift("#{ops.size} opération(s) :").join("\n")
  end

  def describe(input)
    op = catalog.find(input[:method], input[:path])
    return "Opération inconnue : #{input[:method]} #{input[:path]}. Cherche-la avec api_operations." unless op

    tronquer(JSON.pretty_generate(catalog.describe(op)))
  end

  def write(input)
    method = input[:method].to_s.upcase
    return "`method` doit valoir #{WRITE_METHODS.join(', ')} — pour lire, utilise api_read." unless WRITE_METHODS.include?(method)

    call(method, input)
  end

  def call(method, input)
    response = preserving_current do
      client.call(method, input[:path], query: hash_arg(input[:query]),
                  body: method == "GET" ? nil : hash_arg(input[:body]), hub_id: hub.id)
    end
    tronquer("HTTP #{response.status}\n#{response.body}")
  end

  # L'API pose `Current.user` et `Current.hub` pour la requête qu'elle sert. Ici,
  # elle tourne DANS le job de Nova : sans cette parenthèse, le job continuerait
  # avec les attributs laissés par la dernière requête.
  def preserving_current
    saved = Current.attributes.dup
    yield
  ensure
    Current.reset
    saved.each { |key, value| Current.public_send("#{key}=", value) }
  end

  def client
    @client ||= Mcp::ApiClient.new(token: raw_token, base_url: base_url)
  end

  def raw_token
    @token ||= ApiToken.create!(user: user, hub: hub, name: TOKEN_NAME, scopes: SCOPES,
                                expires_at: TOKEN_TTL.from_now)
    @token.raw_token
  end

  def base_url
    host = Rails.application.config.action_mailer.default_url_options&.dig(:host).presence || "localhost"
    "https://#{host}"
  end

  def catalog
    @catalog ||= Mcp::ApiCatalog.new
  end

  def hash_arg(value)
    value.is_a?(Hash) ? value.to_h : nil
  end

  def tronquer(text)
    return text if text.length <= MAX_TEXT

    "#{text[0, MAX_TEXT]}\n…[réponse tronquée à #{MAX_TEXT} caractères — pagine (offset, limit) ou filtre davantage]"
  end
end
