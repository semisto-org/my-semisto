module Magnific
  class Error < StandardError; end

  # 2026-11-04 — LE TUYAU vers l'API Magnific (génération d'images), pour les
  # écussons des missions Food Forest Heroes. Isolé pour qu'un test le
  # remplace par un double : aucun test n'appelle Magnific.
  #
  #   start(prompt)  → POST /v1/ai/text-to-image/seedream-v4 : l'id de la tâche ;
  #   status(id)     → GET  /v1/ai/text-to-image/seedream-v4/{id} :
  #                    [statut, urls des images générées] ;
  #   download(url)  → les octets de l'image.
  #
  # La clé vient de `MAGNIFIC_API_KEY` (variable d'environnement, posée dans
  # Coolify). Sans clé, rien ne part.
  class Client
    BASE_URL = "https://api.magnific.com".freeze
    PATH = "/v1/ai/text-to-image/seedream-v4".freeze
    OPEN_TIMEOUT = 5
    READ_TIMEOUT = 30

    def self.configured? = ENV["MAGNIFIC_API_KEY"].present?

    def initialize(key: ENV["MAGNIFIC_API_KEY"])
      @key = key
    end

    def start(prompt)
      body = request(Net::HTTP::Post, PATH, { prompt: prompt, aspect_ratio: "square_1_1" })
      body.dig("data", "task_id") || raise(Error, "Magnific : pas de tâche")
    end

    def status(task_id)
      data = request(Net::HTTP::Get, "#{PATH}/#{task_id}")["data"] || {}
      [ data["status"].to_s, Array(data["generated"]) ]
    end

    def download(url)
      uri = URI(url)
      raise Error, "Magnific : adresse d'image refusée" unless uri.is_a?(URI::HTTPS)
      reponse = http(uri).request(Net::HTTP::Get.new(uri))
      raise Error, "Magnific : image HTTP #{reponse.code}" unless reponse.is_a?(Net::HTTPSuccess)
      reponse.body
    rescue SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError => e
      raise Error, "Magnific injoignable (#{e.class})"
    end

    private

    def request(klass, path, payload = nil)
      raise Error, "MAGNIFIC_API_KEY absente" if @key.blank?
      uri = URI("#{BASE_URL}#{path}")
      req = klass.new(uri)
      req["x-magnific-api-key"] = @key
      req["accept"] = "application/json"
      if payload
        req["content-type"] = "application/json"
        req.body = payload.to_json
      end
      reponse = http(uri).request(req)
      raise Error, "Magnific : HTTP #{reponse.code} #{reponse.body.to_s.first(200)}" unless reponse.is_a?(Net::HTTPSuccess)
      JSON.parse(reponse.body.to_s)
    rescue JSON::ParserError
      raise Error, "Magnific : réponse illisible"
    rescue SocketError, SystemCallError, Net::OpenTimeout, Net::ReadTimeout, OpenSSL::SSL::SSLError => e
      raise Error, "Magnific injoignable (#{e.class})"
    end

    def http(uri)
      Net::HTTP.new(uri.host, uri.port).tap do |h|
        h.use_ssl = uri.scheme == "https"
        h.open_timeout = OPEN_TIMEOUT
        h.read_timeout = READ_TIMEOUT
      end
    end
  end
end
