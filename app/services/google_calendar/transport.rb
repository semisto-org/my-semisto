module GoogleCalendar
  # Le TUYAU, et rien d'autre : quatre verbes HTTP, du JSON en retour. Isolé du
  # client pour qu'un test puisse le remplacer par un double et vérifier la
  # FORME de l'appel (la méthode, l'URL, le corps exact, l'en-tête) sans jamais
  # toucher à la vraie API Google — règle de la tranche : aucun test n'appelle
  # Google.
  #
  # ── Pourquoi un transport à part, et pas celui de Meet ──────────────────────
  # `GoogleMeet::Transport` ne connaît que POST (form et JSON) : Calendar a
  # besoin de PATCH (le miroir) et de DELETE (la corbeille). Et surtout, les
  # `raise` d'un transport nomment LEUR classe d'erreur par résolution lexicale :
  # réutiliser celui de Meet ferait remonter des `GoogleMeet::ApiError` d'un
  # appel Calendar, ce qui casserait le caviardage-à-la-racine du module (chaque
  # module a le sien) et rendrait les `rescue` des contrôleurs faux. Le partager
  # demanderait d'injecter la classe d'erreur — plus de machinerie que les
  # cinquante lignes que ça économise.
  class Transport
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 20

    # Le POST form-encodé de l'échange de jeton (OAuth 2.0, grant
    # `refresh_token`) — identique à celui de Meet, c'est le même jeton.
    def post_form(url, params)
      uri = URI(url)
      query = Net::HTTP::Post.new(uri)
      query.set_form_data(params)
      run_code(uri, query)
    end

    # GET : lire la liste des événements de l'agenda (le ménage des orphelins).
    def get_json(url, bearer:)
      uri = URI(url)
      query = Net::HTTP::Get.new(uri)
      query["authorization"] = "Bearer #{bearer}"
      run_code(uri, query)
    end

    def post_json(url, body, bearer:) = write(Net::HTTP::Post, url, body, bearer)
    def patch_json(url, body, bearer:) = write(Net::HTTP::Patch, url, body, bearer)

    # DELETE : Google répond 204 sans corps. Un `204` n'est pas une réponse
    # illisible, c'est une réponse vide — d'où le chemin à part.
    def delete(url, bearer:)
      uri = URI(url)
      query = Net::HTTP::Delete.new(uri)
      query["authorization"] = "Bearer #{bearer}"
      run_code(uri, query, empty_allowed: true)
    end

    private

    def write(klass, url, body, bearer)
      uri = URI(url)
      query = klass.new(uri)
      query["authorization"] = "Bearer #{bearer}"
      query["content-type"] = "application/json"
      query.body = body.to_json
      run_code(uri, query)
    end

    def run_code(uri, query, empty_allowed: false)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      answer = http.request(query)
      # Le message d'erreur ne reprend JAMAIS la requête : celle de l'échange de
      # jeton porte le secret client et le jeton de rafraîchissement, et celle
      # d'un événement porte les adresses e-mail de tout le monde.
      raise ApiError.new(detail(answer), code: refusal(answer)) unless answer.is_a?(Net::HTTPSuccess)
      return {} if empty_allowed && answer.body.to_s.strip.empty?

      JSON.parse(answer.body.to_s)
    rescue JSON::ParserError
      raise ApiError, "réponse illisible de Google (#{answer&.code})"
    rescue SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout => e
      raise ApiError, "Google injoignable (#{e.class})"
    end

    # Ce que Google dit de son refus, borné : `error_description` (OAuth) ou
    # `error.message` (API), sinon le statut. Tronqué — un corps d'erreur peut
    # être long, et il finit dans un flash.
    def detail(answer)
      body = JSON.parse(answer.body.to_s)
      message = body["error_description"].presence ||
                body.dig("error", "message").presence ||
                (body["error"].is_a?(String) ? body["error"] : nil)
      "#{answer.code} #{message.presence || answer.message}".truncate(200)
    rescue JSON::ParserError
      "#{answer.code} #{answer.message}"
    end

    # Le SLUG du refus, quand Google en donne un : `invalid_grant` côté OAuth,
    # `PERMISSION_DENIED` / `ACCESS_TOKEN_SCOPE_INSUFFICIENT` côté API, et
    # `notFound` / `rateLimitExceeded` dans les `details`/`errors` de Calendar
    # v3, qui parle encore le dialecte des anciennes API Google.
    def refusal(answer)
      body = JSON.parse(answer.body.to_s)
      return body["error"] if body["error"].is_a?(String)

      body.dig("error", "status").presence ||
        body.dig("error", "details")&.filter_map { |d| d["reason"] }&.first ||
        body.dig("error", "errors")&.filter_map { |d| d["reason"] }&.first
    rescue JSON::ParserError
      nil
    end
  end
end
