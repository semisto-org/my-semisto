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
      query = Net::HTTP::Post.new(uri)
      query["authorization"] = "Bearer #{@token}"
      query["content-type"] = "application/json"
      query["accept"] = "application/json, text/event-stream"
      query.body = { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: name, arguments: arguments } }.to_json

      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      answer = http.request(query)
      raise Error, "Designer : HTTP #{answer.code}" unless answer.is_a?(Net::HTTPSuccess)

      resultat(JSON.parse(answer.body.to_s))
    rescue JSON::ParserError
      raise Error, "Designer : réponse illisible"
    rescue SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError => e
      raise Error, "Designer injoignable (#{e.class})"
    end

    private

    # Le résultat structuré quand le serveur le donne, sinon le JSON du premier
    # bloc texte (c'est la même donnée, sérialisée).
    def resultat(body)
      raise Error, "Designer : #{body.dig('error', 'message')}" if body["error"]

      res = body["result"] || {}
      text = Array(res["content"]).find { |c| c["type"] == "text" }&.dig("text")
      raise Error, "Designer : #{text.to_s.first(200)}" if res["isError"]

      res["structuredContent"] || JSON.parse(text.to_s)
    end
  end
end
