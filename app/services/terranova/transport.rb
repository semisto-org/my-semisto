module Terranova
  # One request to Terranova: [status, parsed body]. The waits are short: a screen of
  # My Semisto is behind each call.
  class Transport
    OPEN_TIMEOUT = 3
    READ_TIMEOUT = 8

    def get(path, headers) = run(Net::HTTP::Get, path, headers)
    def post(path, headers) = run(Net::HTTP::Post, path, headers)

    private

    def run(verb, path, headers)
      uri = URI("#{Terranova.base_url}#{path}")
      request = verb.new(uri)
      request["accept"] = "application/json"
      headers.each { |name, value| request[name] = value }
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = READ_TIMEOUT
      response = http.request(request)
      [ response.code.to_i, JSON.parse(response.body.presence || "{}") ]
    rescue JSON::ParserError, SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::ProtocolError
      raise Error.new("unreachable")
    end
  end
end
