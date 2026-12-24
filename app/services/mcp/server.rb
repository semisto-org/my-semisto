module Mcp
  # LE SERVEUR MCP DE TERRANOVA — JSON-RPC 2.0, transport « Streamable HTTP »
  # sans état (chaque POST porte sa réponse JSON, aucun flux SSE).
  #
  # Ce que le serveur EXPOSE, c'est l'API privée tout entière, et rien d'autre :
  #   • `list_operations` / `describe_operation` lisent la spec OpenAPI générée ;
  #   • `api_read` / `api_write` rejouent une opération avec le jeton de la
  #     personne (`Mcp::ApiClient`) — mêmes gardes, mêmes refus nommés ;
  #   • `whoami` et `search` sont deux raccourcis vers ce que tout agent fait en
  #     premier : savoir qui il est, et retrouver quelque chose.
  #
  # Pas d'outil « métier » écrit à la main : la parité avec l'interface est celle
  # de l'API, que la porte de complétude tient à jour (`Recording.recordable_types`
  # itéré en CI). Ce qui manque à l'API manque ici — et se répare là-bas, une fois.
  class Server
    PROTOCOL_VERSIONS = %w[2025-11-25 2025-06-18 2025-03-26 2024-11-05].freeze
    SERVER_INFO = { "name" => "terranova", "title" => "My Semisto", "version" => "1.0.0" }.freeze
    MAX_TEXT = 60_000
    WRITE_METHODS = %w[POST PUT PATCH DELETE].freeze

    PARSE_ERROR = -32_700
    INVALID_REQUEST = -32_600
    METHOD_NOT_FOUND = -32_601
    INVALID_PARAMS = -32_602

    INSTRUCTIONS = <<~TXT.freeze
      My Semisto (my.semisto.org) est l'application interne de Semisto (projets, to-dos, messages, documents, agenda et réunions, Academy, Design, pépinière, finances…). Tu agis AU NOM de la personne connectée : tu vois et tu modifies exactement ce qu'elle peut voir et modifier dans l'interface, pas plus.

      Méthode :
      1. `whoami` dit qui tu es, tes hubs (et leur `id`) et tes droits. Le hub par défaut est celui choisi à la connexion ; passe `hub_id` aux outils pour en viser un autre.
      2. `search` retrouve un contenu par mots-clés ; `api_read` sur `/projects` liste les projets.
      3. Pour tout le reste, `list_operations` (filtre par mots-clés, ex. « todo », « payment », « agenda ») puis `describe_operation` donnent la forme exacte d'une requête ; `api_read` (GET) et `api_write` (POST/PUT/PATCH/DELETE) l'exécutent.

      Presque tout contenu est un « recording » : `/recordings` (type, project_id, parent…) crée, lit et modifie to-dos, messages, documents, événements, cartes, etc. ; ses gestes (commenter, assigner, archiver, déplacer…) sont sous `/recordings/{id}/…`.
      Les paramètres que la spec marque `in: query` peuvent aussi bien voyager dans `body` (JSON) : l'API lit les deux. Les corps riches (messages, commentaires, documents) sont en HTML. Les erreurs renvoient un `code` nommé (ex. `insufficient_scope`, `read_only_project`, `organizers_only`) : explique-le à la personne plutôt que de réessayer à l'aveugle.
      Fichiers : un recording Upload porte un bloc `file` (nom, type, taille, `checksum` MD5) avec un `download_url` signé et temporaire (`expires_at`, 30 min) qui se télécharge SANS jeton ni session : passe-le tel quel à un autre service (ex. `import_from_url` de Semisto Designer) pour y copier le fichier ; relis le recording pour en obtenir un neuf une fois expiré. Les fichiers glissés dans un document sortent de même dans `attachments`. `GET /vaults/{id}?recursive=true` liste tout un dossier Docs & Fichiers (sous-dossiers et fichiers) en un appel. Pour ENVOYER un fichier (ex. le justificatif d'une dépense ou d'une recette) : `api_write` POST `/direct_uploads` (filename, byte_size, checksum MD5 en base64, content_type) rend un `signed_id` et une commande `curl` qui PUT les octets, sans jeton ; lance-la, puis passe `documents: [signed_id]` au POST ou PATCH de la pièce. La Bibliothèque du collectif (hors projet) vit sous `/my/library` : dossiers (`/my/library/folders`), fichiers (POST `/my/library/uploads` avec les `signed_ids`), documents, liens, déplacer, renommer, corbeille ; `list_operations library` les donne toutes.
      Emails : quand la personne te demande d'écrire un email depuis sa boîte ou une boîte partagée de Semisto, laisse un BROUILLON : POST `/mail/drafts`, avec `conversation_id` pour répondre (retrouve la conversation par GET `/mail/conversations?view=search&q=…`) ou `mailbox_id`, `to` et `subject` pour un nouvel email (GET `/mail` donne les boîtes). Rien ne part : donne-lui l'`url` rendue, elle y relit, corrige, envoie ou supprime. Si elle veut autre chose, PATCH le même brouillon au lieu d'en créer un second. Un `insufficient_scope` sur `/mail` veut dire que la connexion date d'avant l'espace Mail : la personne déconnecte puis reconnecte My Semisto dans les réglages de Claude.
      Avant une écriture irréversible (supprimer, fusionner, rembourser, archiver un ping…), demande confirmation.
    TXT

    def initialize(token:, base_url:, remote_ip: nil)
      @client = ApiClient.new(token: token, base_url: base_url, remote_ip: remote_ip)
    end

    # `payload` est le JSON déjà parsé : un objet, ou un lot (tableau).
    # Rend `nil` quand il n'y a rien à répondre (notifications seules).
    def handle(payload)
      if payload.is_a?(Array)
        return error_response(nil, INVALID_REQUEST, "Lot vide") if payload.empty?
        responses = payload.filter_map { |message| handle_message(message) }
        responses.presence
      else
        handle_message(payload)
      end
    end

    def self.parse_error
      { "jsonrpc" => "2.0", "id" => nil, "error" => { "code" => PARSE_ERROR, "message" => "Parse error" } }
    end

    private

    attr_reader :client

    def handle_message(message)
      unless message.is_a?(Hash) && message["jsonrpc"] == "2.0" && message["method"].is_a?(String)
        # Une réponse du client (à une requête serveur que nous n'émettons jamais)
        # n'appelle rien en retour.
        return nil if message.is_a?(Hash) && (message.key?("result") || message.key?("error"))
        return error_response(message.is_a?(Hash) ? message["id"] : nil, INVALID_REQUEST, "Invalid Request")
      end

      notification = !message.key?("id")
      result = dispatch(message["method"], message["params"] || {})
      return nil if notification

      { "jsonrpc" => "2.0", "id" => message["id"], "result" => result }
    rescue RpcError => e
      notification ? nil : error_response(message["id"], e.code, e.message)
    end

    class RpcError < StandardError
      attr_reader :code

      def initialize(code, message)
        @code = code
        super(message)
      end
    end

    def dispatch(method, params)
      case method
      when "initialize" then initialize_result(params)
      when "ping" then {}
      when "tools/list" then { "tools" => tools }
      when "tools/call" then call_tool(params)
      when "resources/list" then { "resources" => [] }
      when "resources/templates/list" then { "resourceTemplates" => [] }
      when "prompts/list" then { "prompts" => [] }
      when %r{\Anotifications/} then {}
      else raise RpcError.new(METHOD_NOT_FOUND, "Method not found: #{method}")
      end
    end

    def initialize_result(params)
      asked = params["protocolVersion"].to_s
      {
        "protocolVersion" => PROTOCOL_VERSIONS.include?(asked) ? asked : PROTOCOL_VERSIONS.first,
        "capabilities" => { "tools" => { "listChanged" => false } },
        "serverInfo" => SERVER_INFO,
        "instructions" => INSTRUCTIONS
      }
    end

    # ── Les outils ──────────────────────────────────────────────────────────

    HUB_ID = { "type" => "integer", "description" => "Hub visé (cf. whoami). Par défaut : le hub choisi à la connexion." }.freeze
    PATH = { "type" => "string", "description" => "Chemin de l'API, relatif à /api/v1 — ex. « /recordings/42 » ou « /projects »." }.freeze
    QUERY = { "type" => "object", "description" => "Paramètres de query string (filtres, pagination). Les tableaux sont acceptés.", "additionalProperties" => true }.freeze

    def tools
      [
        tool("whoami", "Qui suis-je : la personne connectée, ses hubs (avec leur id et son rôle), ses droits d'interface et les scopes effectifs du jeton.",
             {}, read_only: true),
        tool("search", "Recherche globale dans My Semisto (insensible aux accents), bornée à ce que la personne peut voir. Rend des recordings (id, type, titre, projet).",
             { "q" => { "type" => "string", "description" => "Mots recherchés" },
               "type" => { "type" => "string", "description" => "Type de recording pour filtrer (Todo, Message, Document, ScheduleEntry, Card, Contact…) — optionnel" },
               "project_id" => { "type" => "integer", "description" => "Restreindre à un projet — optionnel" },
               "hub_id" => HUB_ID },
             required: %w[q], read_only: true),
        tool("list_operations", "Catalogue des opérations de l'API My Semisto (méthode, chemin, résumé). Filtre par mots-clés et/ou par section (premier segment du chemin : recordings, projects, payments, academio…). Sans filtre : les sections et leur nombre d'opérations.",
             { "query" => { "type" => "string", "description" => "Mots-clés (tous requis), ex. « todo assign » ou « payment refund »" },
               "section" => { "type" => "string", "description" => "Section, ex. « recordings », « projects », « academio »" } },
             read_only: true),
        tool("describe_operation", "Détail complet d'une opération : paramètres, corps attendu, schémas. À lire avant un api_write.",
             { "method" => { "type" => "string", "enum" => %w[GET POST PUT PATCH DELETE] },
               "path" => { "type" => "string", "description" => "Gabarit (« /recordings/{id}/comments ») ou chemin concret (« /recordings/42/comments »)" } },
             required: %w[method path], read_only: true),
        tool("api_read", "Exécute une LECTURE (GET) sur l'API My Semisto au nom de la personne connectée. Rend le statut HTTP et le JSON. " \
                         "Un recording Upload y porte `file.download_url` : une URL signée et temporaire (voir `file.expires_at`), téléchargeable sans jeton, à passer à un autre service pour copier le fichier. " \
                         "`/vaults/{id}?recursive=true` liste tout un dossier Docs & Fichiers.",
             { "path" => PATH, "query" => QUERY, "hub_id" => HUB_ID },
             required: %w[path], read_only: true),
        tool("api_write", "Exécute une ÉCRITURE (POST, PUT, PATCH ou DELETE) sur l'API My Semisto au nom de la personne connectée : créer, modifier, commenter, assigner, archiver, supprimer… Mêmes droits et mêmes refus que l'interface. Lis describe_operation d'abord.",
             { "method" => { "type" => "string", "enum" => WRITE_METHODS },
               "path" => PATH,
               "body" => { "type" => "object", "description" => "Corps JSON de la requête", "additionalProperties" => true },
               "query" => QUERY,
               "hub_id" => HUB_ID },
             required: %w[method path], read_only: false)
      ]
    end

    def tool(name, description, properties, required: [], read_only:)
      schema = { "type" => "object", "properties" => properties }
      schema["required"] = required if required.any?
      {
        "name" => name,
        "description" => description,
        "inputSchema" => schema,
        "annotations" => {
          "readOnlyHint" => read_only,
          "destructiveHint" => !read_only,
          "openWorldHint" => false
        }
      }
    end

    def call_tool(params)
      name = params["name"].to_s
      args = params["arguments"].is_a?(Hash) ? params["arguments"] : {}
      case name
      when "whoami" then api_result(client.call("GET", "/me", hub_id: args["hub_id"]))
      when "search" then search(args)
      when "list_operations" then list_operations(args)
      when "describe_operation" then describe_operation(args)
      when "api_read" then api_read(args)
      when "api_write" then api_write(args)
      else raise RpcError.new(INVALID_PARAMS, "Unknown tool: #{name}")
      end
    rescue ApiClient::InvalidPath => e
      text_result("Chemin refusé : #{e.message}. Donne un chemin de l'API relatif à /api/v1, ex. « /recordings/42 ».", error: true)
    end

    def search(args)
      q = args["q"].to_s.strip
      return text_result("`q` est requis.", error: true) if q.empty?
      query = { "q" => q, "type" => args["type"].presence, "project_id" => args["project_id"].presence }.compact
      api_result(client.call("GET", "/search", query: query, hub_id: args["hub_id"]))
    end

    def list_operations(args)
      cat = catalog
      if args["query"].blank? && args["section"].blank?
        lines = cat.sections.map { |section, count| "- #{section} (#{count})" }
        return text_result("#{cat.operations.size} opérations, par section :\n#{lines.join("\n")}\n\n" \
                           "Filtre avec `query` (mots-clés) ou `section` pour voir les opérations.")
      end

      ops = cat.search(query: args["query"], section: args["section"])
      return text_result("Aucune opération ne correspond. Essaie d'autres mots-clés (en anglais : todo, comment, payment…) ou une section.") if ops.empty?

      lines = ops.map { |op| "#{op.key} — #{op.summary.truncate(ApiCatalog::SUMMARY_MAX)}" }
      text_result("#{ops.size} opération(s) :\n#{lines.join("\n")}")
    end

    def describe_operation(args)
      op = catalog.find(args["method"], args["path"])
      return text_result("Opération inconnue : #{args['method']} #{args['path']}. Cherche-la avec list_operations.", error: true) unless op
      text_result(JSON.pretty_generate(catalog.describe(op)))
    end

    def api_read(args)
      api_result(client.call("GET", args["path"], query: hash_arg(args["query"]), hub_id: args["hub_id"]))
    end

    def api_write(args)
      method = args["method"].to_s.upcase
      unless WRITE_METHODS.include?(method)
        return text_result("`method` doit valoir #{WRITE_METHODS.join(', ')} — pour lire, utilise api_read.", error: true)
      end
      api_result(client.call(method, args["path"], query: hash_arg(args["query"]),
                                                  body: hash_arg(args["body"]), hub_id: args["hub_id"]))
    end

    def hash_arg(value)
      value.is_a?(Hash) ? value : nil
    end

    def api_result(response)
      text = "HTTP #{response.status}\n#{response.body}"
      if text.length > MAX_TEXT
        text = "#{text[0, MAX_TEXT]}\n…[réponse tronquée à #{MAX_TEXT} caractères — pagine (offset, limit) ou filtre davantage]"
      end
      text_result(text, error: !response.ok?)
    end

    def text_result(text, error: false)
      { "content" => [ { "type" => "text", "text" => text } ], "isError" => error }
    end

    def error_response(id, code, message)
      { "jsonrpc" => "2.0", "id" => id, "error" => { "code" => code, "message" => message } }
    end

    def catalog
      @catalog ||= ApiCatalog.new
    end
  end
end
