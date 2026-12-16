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
      requete = Net::HTTP::Post.new(uri)
      requete.set_form_data(params)
      executer(uri, requete)
    end

    # GET : lire la liste des événements de l'agenda (le ménage des orphelins).
    def get_json(url, bearer:)
      uri = URI(url)
      requete = Net::HTTP::Get.new(uri)
      requete["authorization"] = "Bearer #{bearer}"
      executer(uri, requete)
    end

    def post_json(url, body, bearer:) = ecrire(Net::HTTP::Post, url, body, bearer)
    def patch_json(url, body, bearer:) = ecrire(Net::HTTP::Patch, url, body, bearer)

    # DELETE : Google répond 204 sans corps. Un `204` n'est pas une réponse
    # illisible, c'est une réponse vide — d'où le chemin à part.
    def delete(url, bearer:)
      uri = URI(url)
      requete = Net::HTTP::Delete.new(uri)
      requete["authorization"] = "Bearer #{bearer}"
      executer(uri, requete, vide_permis: true)
    end

    private

    def ecrire(classe, url, body, bearer)
      uri = URI(url)
      requete = classe.new(uri)
      requete["authorization"] = "Bearer #{bearer}"
      requete["content-type"] = "application/json"
      requete.body = body.to_json
      executer(uri, requete)
    end

    def executer(uri, requete, vide_permis: false)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      reponse = http.request(requete)
      # Le message d'erreur ne reprend JAMAIS la requête : celle de l'échange de
      # jeton porte le secret client et le jeton de rafraîchissement, et celle
      # d'un événement porte les adresses e-mail de tout le monde.
      raise ApiError.new(detail(reponse), code: refus(reponse)) unless reponse.is_a?(Net::HTTPSuccess)
      return {} if vide_permis && reponse.body.to_s.strip.empty?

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
    # `PERMISSION_DENIED` / `ACCESS_TOKEN_SCOPE_INSUFFICIENT` côté API, et
    # `notFound` / `rateLimitExceeded` dans les `details`/`errors` de Calendar
    # v3, qui parle encore le dialecte des anciennes API Google.
    def refus(reponse)
      corps = JSON.parse(reponse.body.to_s)
      return corps["error"] if corps["error"].is_a?(String)

      corps.dig("error", "status").presence ||
        corps.dig("error", "details")&.filter_map { |d| d["reason"] }&.first ||
        corps.dig("error", "errors")&.filter_map { |d| d["reason"] }&.first
    rescue JSON::ParserError
      nil
    end
  end
end
