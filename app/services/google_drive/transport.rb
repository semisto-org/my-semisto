module GoogleDrive
  # Le TUYAU, et rien d'autre : l'échange de jeton et deux GET. Isolé du client
  # pour qu'un test le remplace par un double — aucun test n'appelle Google.
  # Un transport à part plutôt que celui de Meet ou d'Agenda pour la raison
  # donnée dans `GoogleCalendar::Transport` : chaque module lève SA classe
  # d'erreur.
  class Transport
    OPEN_TIMEOUT = 3
    READ_TIMEOUT = 8

    Binaire = Data.define(:content_type, :corps)

    def post_form(url, params)
      uri = URI(url)
      requete = Net::HTTP::Post.new(uri)
      requete.set_form_data(params)
      JSON.parse(executer(uri, requete).body.to_s)
    rescue JSON::ParserError
      raise ApiError, "réponse illisible de Google"
    end

    def get_json(url, bearer:)
      JSON.parse(executer(URI(url), get(url, bearer)).body.to_s)
    rescue JSON::ParserError
      raise ApiError, "réponse illisible de Google"
    end

    # Une vignette, bornée : on lit au plus `max_octets`, puis on coupe.
    def get_binaire(url, bearer:, max_octets:)
      uri = URI(url)
      corps = +""
      type = nil
      connexion(uri).start do |http|
        http.request(get(url, bearer)) do |reponse|
          raise ApiError.new(detail(reponse), code: refus(reponse)) unless reponse.is_a?(Net::HTTPSuccess)

          type = reponse["content-type"].to_s.split(";").first.to_s.strip.downcase
          reponse.read_body do |morceau|
            corps << morceau
            break if corps.bytesize >= max_octets
          end
        end
      end
      Binaire.new(content_type: type, corps: corps)
    rescue SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError, IOError => e
      raise ApiError, "Google injoignable (#{e.class})"
    end

    private

    def get(url, bearer)
      requete = Net::HTTP::Get.new(URI(url))
      requete["authorization"] = "Bearer #{bearer}"
      requete
    end

    def connexion(uri)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      http
    end

    def executer(uri, requete)
      reponse = connexion(uri).request(requete)
      # Le message ne reprend JAMAIS la requête : celle de l'échange de jeton
      # porte le secret client et le jeton de rafraîchissement.
      raise ApiError.new(detail(reponse), code: refus(reponse)) unless reponse.is_a?(Net::HTTPSuccess)

      reponse
    rescue SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError => e
      raise ApiError, "Google injoignable (#{e.class})"
    end

    def detail(reponse)
      corps = JSON.parse(reponse.body.to_s)
      message = corps["error_description"].presence || corps.dig("error", "message").presence ||
                (corps["error"].is_a?(String) ? corps["error"] : nil)
      "#{reponse.code} #{message.presence || reponse.message}".truncate(200)
    rescue JSON::ParserError
      "#{reponse.code} #{reponse.message}"
    end

    def refus(reponse)
      corps = JSON.parse(reponse.body.to_s)
      return corps["error"] if corps["error"].is_a?(String)

      corps.dig("error", "status").presence || corps.dig("error", "errors", 0, "reason").presence
    rescue JSON::ParserError
      nil
    end
  end
end
