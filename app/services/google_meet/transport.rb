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
      requete = Net::HTTP::Post.new(uri)
      requete.set_form_data(params)
      executer(uri, requete)
    end

    # Le POST JSON des appels d'API, porteur du jeton d'accès.
    # 2026-10-28 (Michael) — la lecture des présents dans une visio (`conferenceRecords`).
    def get_json(url, params = {}, bearer:)
      uri = URI(url)
      uri.query = URI.encode_www_form(params) if params.any?
      requete = Net::HTTP::Get.new(uri)
      requete["authorization"] = "Bearer #{bearer}"
      executer(uri, requete)
    end

    def post_json(url, body, bearer:)
      uri = URI(url)
      requete = Net::HTTP::Post.new(uri)
      requete["authorization"] = "Bearer #{bearer}"
      requete["content-type"] = "application/json"
      requete.body = body.to_json
      executer(uri, requete)
    end

    private

    def executer(uri, requete)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      reponse = http.request(requete)
      # Le message d'erreur ne reprend JAMAIS la requête : celle de l'échange
      # de jeton porte le secret client et le jeton de rafraîchissement.
      raise ApiError.new(detail(reponse), code: refus(reponse)) unless reponse.is_a?(Net::HTTPSuccess)

      JSON.parse(reponse.body.to_s)
    rescue JSON::ParserError
      raise ApiError, "réponse illisible de Google (#{reponse&.code})"
    rescue SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout => e
      raise ApiError, "Google injoignable (#{e.class})"
    end

    # Ce que Google dit de son refus, borné : `error_description` (OAuth) ou
    # `error.message` (API), sinon le statut. Tronqué — un corps d'erreur peut
    # être long, et il finit dans un flash.
    def detail(reponse)
      corps = JSON.parse(reponse.body.to_s)
      message = corps["error_description"].presence ||
                corps.dig("error", "message").presence ||
                (corps["error"].is_a?(String) ? corps["error"] : nil)
      "#{reponse.code} #{message.presence || reponse.message}".truncate(200)
    rescue JSON::ParserError
      "#{reponse.code} #{reponse.message}"
    end

    # Le SLUG du refus, quand Google en donne un : `invalid_grant` côté OAuth,
    # `PERMISSION_DENIED` / `ACCESS_TOKEN_SCOPE_INSUFFICIENT` côté API. C'est
    # lui, et pas le texte anglais, qui permet au client de traduire le refus en
    # geste à refaire.
    def refus(reponse)
      corps = JSON.parse(reponse.body.to_s)
      return corps["error"] if corps["error"].is_a?(String)

      corps.dig("error", "status").presence ||
        corps.dig("error", "details")&.filter_map { |d| d["reason"] }&.first
    rescue JSON::ParserError
      nil
    end
  end
end
