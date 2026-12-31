module GoogleDrive
  # Le TUYAU, et rien d'autre : l'échange de jeton et deux GET. Isolé du client
  # pour qu'un test le remplace par un double — aucun test n'appelle Google.
  # Un transport à part plutôt que celui de Meet ou d'Agenda pour la raison
  # donnée dans `GoogleCalendar::Transport` : chaque module lève SA classe
  # d'erreur.
  class Transport
    OPEN_TIMEOUT = 3
    READ_TIMEOUT = 8

    Binary = Data.define(:content_type, :body)

    def post_form(url, params)
      uri = URI(url)
      query = Net::HTTP::Post.new(uri)
      query.set_form_data(params)
      JSON.parse(run_code(uri, query).body.to_s)
    rescue JSON::ParserError
      raise ApiError, "réponse illisible de Google"
    end

    def get_json(url, bearer:)
      JSON.parse(run_code(URI(url), get(url, bearer)).body.to_s)
    rescue JSON::ParserError
      raise ApiError, "réponse illisible de Google"
    end

    # Une vignette, bornée : on lit au plus `max_bytes`, puis on coupe.
    def get_binary(url, bearer:, max_bytes:)
      uri = URI(url)
      body = +""
      type = nil
      connection_for(uri).start do |http|
        http.request(get(url, bearer)) do |answer|
          raise ApiError.new(detail(answer), code: refusal(answer)) unless answer.is_a?(Net::HTTPSuccess)

          type = answer["content-type"].to_s.split(";").first.to_s.strip.downcase
          answer.read_body do |chunk|
            body << chunk
            break if body.bytesize >= max_bytes
          end
        end
      end
      Binary.new(content_type: type, body: body)
    rescue SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError, IOError => e
      raise ApiError, "Google injoignable (#{e.class})"
    end

    private

    def get(url, bearer)
      query = Net::HTTP::Get.new(URI(url))
      query["authorization"] = "Bearer #{bearer}"
      query
    end

    def connection_for(uri)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      http
    end

    def run_code(uri, query)
      answer = connection_for(uri).request(query)
      # Le message ne reprend JAMAIS la requête : celle de l'échange de jeton
      # porte le secret client et le jeton de rafraîchissement.
      raise ApiError.new(detail(answer), code: refusal(answer)) unless answer.is_a?(Net::HTTPSuccess)

      answer
    rescue SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError => e
      raise ApiError, "Google injoignable (#{e.class})"
    end

    def detail(answer)
      body = JSON.parse(answer.body.to_s)
      message = body["error_description"].presence || body.dig("error", "message").presence ||
                (body["error"].is_a?(String) ? body["error"] : nil)
      "#{answer.code} #{message.presence || answer.message}".truncate(200)
    rescue JSON::ParserError
      "#{answer.code} #{answer.message}"
    end

    def refusal(answer)
      body = JSON.parse(answer.body.to_s)
      return body["error"] if body["error"].is_a?(String)

      body.dig("error", "status").presence || body.dig("error", "errors", 0, "reason").presence
    rescue JSON::ParserError
      nil
    end
  end
end
