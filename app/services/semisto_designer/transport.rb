module SemistoDesigner
  # Le TUYAU vers le serveur MCP du Designer (HTTP « streamable », sans
  # session, réponses JSON) : un appel d'outil, son résultat structuré. Isolé
  # pour qu'un test le remplace par un double — aucun test n'appelle le
  # Designer.
  class Transport
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 20

    def initialize(base_url: SemistoDesigner.base_url, token: SemistoDesigner.token)
      @base_url = base_url
      @token = token
    end

    def call_tool(name, arguments)
      raise Error, "SEMISTO_DESIGNER_TOKEN absent" if @token.blank?

      uri = URI("#{@base_url}/mcp")
      requete = Net::HTTP::Post.new(uri)
      requete["authorization"] = "Bearer #{@token}"
      requete["content-type"] = "application/json"
      requete["accept"] = "application/json, text/event-stream"
      requete.body = { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: name, arguments: arguments } }.to_json

      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      reponse = http.request(requete)
      raise Error, "Designer : HTTP #{reponse.code}" unless reponse.is_a?(Net::HTTPSuccess)

      resultat(JSON.parse(reponse.body.to_s))
    rescue JSON::ParserError
      raise Error, "Designer : réponse illisible"
    rescue SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError => e
      raise Error, "Designer injoignable (#{e.class})"
    end

    private

    # Le résultat structuré quand le serveur le donne, sinon le JSON du premier
    # bloc texte (c'est la même donnée, sérialisée).
    def resultat(corps)
      raise Error, "Designer : #{corps.dig('error', 'message')}" if corps["error"]

      res = corps["result"] || {}
      texte = Array(res["content"]).find { |c| c["type"] == "text" }&.dig("text")
      raise Error, "Designer : #{texte.to_s.first(200)}" if res["isError"]

      res["structuredContent"] || JSON.parse(texte.to_s)
    end
  end
end
