module GoogleMeet
  # Le TUYAU, et rien d'autre : deux verbes HTTP, du JSON en retour. Isolé du
  # client pour qu'un test puisse le remplacer par un double et vérifier la
  # FORME de l'appel (l'URL, le grant, les paramètres, l'en-tête) sans jamais
  # toucher à la vraie API Google — règle de la tranche : aucun test n'appelle
  # Google.
  class Transport
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 20

    # Le POST form-encodé de l'échange de jeton (OAuth 2.0, grant
    # `refresh_token`).
    def post_form(url, params)
      uri = URI(url)
      query = Net::HTTP::Post.new(uri)
      query.set_form_data(params)
      run_code(uri, query)
    end

    # Le POST JSON des appels d'API, porteur du jeton d'accès.
    # 2026-10-28 (Michael) — la lecture des présents dans une visio (`conferenceRecords`).
    def get_json(url, params = {}, bearer:)
      uri = URI(url)
      uri.query = URI.encode_www_form(params) if params.any?
      query = Net::HTTP::Get.new(uri)
      query["authorization"] = "Bearer #{bearer}"
      run_code(uri, query)
    end

    def post_json(url, body, bearer:)
      uri = URI(url)
      query = Net::HTTP::Post.new(uri)
      query["authorization"] = "Bearer #{bearer}"
      query["content-type"] = "application/json"
      query.body = body.to_json
      run_code(uri, query)
    end

    private

    def run_code(uri, query)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      answer = http.request(query)
      # Le message d'erreur ne reprend JAMAIS la requête : celle de l'échange
      # de jeton porte le secret client et le jeton de rafraîchissement.
      raise ApiError.new(detail(answer), code: refusal(answer)) unless answer.is_a?(Net::HTTPSuccess)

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
    # `PERMISSION_DENIED` / `ACCESS_TOKEN_SCOPE_INSUFFICIENT` côté API. C'est
    # lui, et pas le texte anglais, qui permet au client de traduire le refus en
    # geste à refaire.
    def refusal(answer)
      body = JSON.parse(answer.body.to_s)
      return body["error"] if body["error"].is_a?(String)

      body.dig("error", "status").presence ||
        body.dig("error", "details")&.filter_map { |d| d["reason"] }&.first
    rescue JSON::ParserError
      nil
    end
  end
end
