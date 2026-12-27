module Terranova
  # One request to Terranova: [status, parsed body]. The waits are short: a screen of
  # My Semisto is behind each call.
  class Transport
    OPEN_TIMEOUT = 3
    READ_TIMEOUT = 8

    # A file or a sound to pass on goes through both apps, and Terranova reads it first.
    FILE_TIMEOUT = 60

    # `form`: what to send, as JSON, or as a form when a blob is part of it.
    def call(verb, path, headers, form = nil)
      with_files(form) { |parts| run(Net::HTTP.const_get(verb.to_s.capitalize), path, headers, form, parts) }
    end

    private

    # The blobs of the form, opened: [[name, content, options]], or nil without any.
    def with_files(form, &)
      blobs, words = form.to_a.partition { |_, value| value.is_a?(ActiveStorage::Blob) }
      return yield(nil) if blobs.empty?

      open_blobs(blobs, words.map { |name, value| [ name.to_s, value.to_s ] }, &)
    end

    def open_blobs(blobs, parts, &)
      return yield(parts) if blobs.empty?

      (name, blob), *rest = blobs
      blob.open { |file| open_blobs(rest, parts + [ [ name.to_s, file, { filename: blob.filename.to_s, content_type: blob.content_type.to_s } ] ], &) }
    end

    def run(verb, path, headers, form, parts)
      uri = URI("#{Terranova.base_url}#{path}")
      request = verb.new(uri)
      request["accept"] = "application/json"
      headers.each { |name, value| request[name] = value }
      if parts
        request.set_form(parts, "multipart/form-data")
      elsif form
        request["content-type"] = "application/json"
        request.body = form.to_json
      end
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = http.write_timeout = parts ? FILE_TIMEOUT : READ_TIMEOUT
      response = http.request(request)
      [ response.code.to_i, JSON.parse(response.body.presence || "{}") ]
    rescue JSON::ParserError, SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError, Net::ProtocolError
      raise Error.new("unreachable")
    end
  end
end
