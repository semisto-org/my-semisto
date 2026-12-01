module Mcp
  # L'APPEL D'UNE OPÉRATION DE L'API, DANS LE MÊME PROCESSUS.
  #
  # Le MCP ne réimplémente aucune garde : il rejoue la requête à travers la pile
  # Rack de l'application, AVEC LE JETON DE LA PERSONNE. L'authentification, le
  # hub, les scopes, l'accès projet, les refus nommés du modèle — tout est celui
  # de `/api/v1`, si bien qu'un agent ne peut jamais faire plus que la personne
  # au nom de qui il agit, ni plus que l'API elle-même.
  #
  # Seul `/api/v1/…` est atteignable : le chemin est recomposé ici, jamais pris
  # tel quel, et aucun cookie de session ne voyage.
  #
  # La requête entre par le ROUTEUR, pas par `Rails.application.call` : la pile
  # complète rouvrirait l'exécuteur (`ActionDispatch::Executor#call` fait un
  # `run!(reset: true)`), ce qui clôturerait au passage celui de la requête MCP
  # en cours — `Current` vidé, connexion rendue au pool en plein milieu.
  class ApiClient
    Response = Struct.new(:status, :body, keyword_init: true) do
      def ok? = status < 400

      def json
        JSON.parse(body)
      rescue JSON::ParserError
        nil
      end
    end

    class InvalidPath < StandardError; end

    def initialize(token:, base_url:, remote_ip: nil, app: Rails.application.routes)
      @token = token
      @base_url = base_url
      @remote_ip = remote_ip
      @app = app
    end

    def call(method, path, query: nil, body: nil, hub_id: nil)
      method = method.to_s.upcase
      path = safe_path(path)
      url = "#{@base_url}/api/v1#{path}"
      query_string = query.present? ? Rack::Utils.build_nested_query(query) : nil
      url = "#{url}?#{query_string}" if query_string.present?

      env = Rack::MockRequest.env_for(
        url,
        :method => method,
        :input => body.nil? ? "" : body.to_json,
        "CONTENT_TYPE" => "application/json",
        "HTTP_ACCEPT" => "application/json",
        "HTTP_AUTHORIZATION" => "Bearer #{@token}",
        "REMOTE_ADDR" => @remote_ip || "127.0.0.1"
      )
      env["HTTP_HOST"] = URI(@base_url).then { |u| u.port == u.default_port ? u.host : "#{u.host}:#{u.port}" }
      env["HTTP_X_HUB_ID"] = hub_id.to_s if hub_id.present?
      env.merge!(Rails.application.env_config)

      status, _headers, rack_body = @app.call(env)
      chunks = +""
      rack_body.each { |chunk| chunks << chunk }
      Response.new(status: status.to_i, body: chunks.force_encoding(Encoding::UTF_8))
    rescue InvalidPath
      raise
    rescue StandardError => e
      # Sans le middleware `ShowExceptions`, une exception remonterait jusqu'au
      # client MCP sous forme de 500 opaque : on la rapporte et on la nomme.
      Rails.error.report(e, handled: true, source: "mcp.api_client")
      Response.new(status: 500, body: { error: { code: "internal_error", exception: e.class.name } }.to_json)
    ensure
      rack_body.close if rack_body.respond_to?(:close)
    end

    private

    def safe_path(path)
      path = ApiCatalog.normalize_path(path)
      if path.include?("..") || path.include?("//") || path.match?(/[\s#?\\]/) || path == "/"
        raise InvalidPath, path
      end
      path
    end
  end
end
