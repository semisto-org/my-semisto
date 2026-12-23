module Mailboxes
  # The HTTP pipe, and nothing else: JSON in, JSON out. Errors never quote the
  # request, which carries tokens or people's emails.
  class Transport
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 30
    WRITE_TIMEOUT = 60

    def post_form(url, params)
      request = Net::HTTP::Post.new(URI(url))
      request.set_form_data(params)
      run(request)
    end

    def get(url, params = {}, bearer:)
      uri = URI(url)
      uri.query = URI.encode_www_form(params) if params.any?
      run(Net::HTTP::Get.new(uri), bearer: bearer)
    end

    def post(url, body, bearer:)
      request = Net::HTTP::Post.new(URI(url))
      request["content-type"] = "application/json"
      request.body = body.to_json
      run(request, bearer: bearer)
    end

    private

    def run(request, bearer: nil)
      request["authorization"] = "Bearer #{bearer}" if bearer
      uri = request.uri
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: OPEN_TIMEOUT,
                                                     read_timeout: READ_TIMEOUT, write_timeout: WRITE_TIMEOUT) { |http| http.request(request) }
      body = parse(response)
      return body if response.is_a?(Net::HTTPSuccess)

      raise ApiError.new("#{response.code} #{detail(body)}".strip.truncate(200), code: slug(body), http_status: response.code.to_i)
    rescue SocketError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError, EOFError => e
      raise ApiError.new("Google unreachable (#{e.class})", code: "unreachable")
    end

    def parse(response)
      text = response.body.to_s
      text.blank? ? {} : JSON.parse(text)
    rescue JSON::ParserError
      raise ApiError.new("unreadable answer from Google (#{response.code})", code: "unreadable", http_status: response.code.to_i)
    end

    def detail(body)
      body["error_description"].presence || (body["error"].is_a?(Hash) ? body.dig("error", "message") : body["error"])
    end

    # `invalid_grant` from OAuth, `rateLimitExceeded` or `PERMISSION_DENIED` from the API.
    def slug(body)
      error = body["error"]
      return error if error.is_a?(String)
      return nil unless error.is_a?(Hash)

      Array(error["errors"]).filter_map { |e| e["reason"] }.first || error["status"]
    end
  end
end
