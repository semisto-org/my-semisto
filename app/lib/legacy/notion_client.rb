require "net/http"
require "json"
require "uri"
require "cgi"

module Legacy
  # G9.3 — petit client de l'API Notion officielle, isolé pour la testabilité.
  # Porte UNIQUEMENT : URL de base, en-têtes (Authorization + Notion-Version),
  # pagination (`has_more`/`next_cursor`) et RÉCURSION dans les blocs enfants
  # (`has_children`). Aucune logique métier ici — l'importeur consomme les blocs.
  #
  # Sécurité : le token n'est JAMAIS logué (ni dans les URLs — il vit en en-tête).
  #
  # Injectable en test : l'importeur reçoit un client ; un fake qui répond à
  # `descendant_blocks(page_id)` et `download(url)` suffit à couvrir tout le flux
  # sans WebMock.
  class NotionClient
    BASE_URL = "https://api.notion.com/v1".freeze
    NOTION_VERSION = "2022-06-28".freeze
    PAGE_SIZE = 100
    READ_TIMEOUT = 60 # s — l'API et les URLs signées S3 peuvent être lentes

    class Error < StandardError; end

    # `http` : couche transport injectable (test) — un callable `(uri, headers) →
    # corps String` qui remplace Net::HTTP. Défaut : le vrai transport HTTPS.
    # C'est le SEUL point de contact réseau : le stubber en test exerce la vraie
    # pagination + récursion du client sans WebMock ni réseau.
    def initialize(token:, version: NOTION_VERSION, base_url: BASE_URL, http: nil)
      raise ArgumentError, "token Notion manquant" if token.blank?
      @token = token
      @version = version
      @base_url = base_url
      @http = http
    end

    # Tous les blocs descendants d'une page Notion, À PLAT, en profondeur d'abord :
    # les enfants directs, puis (récursivement) les enfants de tout bloc
    # `has_children` — car les fichiers sont souvent imbriqués sous des puces
    # (`bulleted_list_item`, `toggle`…). Chaque bloc = Hash à clés String (tel que
    # renvoyé par l'API). Pagine chaque niveau.
    def descendant_blocks(block_id)
      acc = []
      collect_children(block_id, acc)
      acc
    end

    # Télécharge une URL signée (fichier hébergé Notion). Retourne le corps binaire
    # (String). Lève Error sur code HTTP non-2xx.
    # `max_bytes` : garde-fou taille (défaut 50 Mo) — au-delà, lève Error.
    def download(url, max_bytes: 50 * 1024 * 1024)
      uri = URI.parse(url)
      body = http_get(uri, headers: {}) # URL signée : PAS d'en-tête Notion (S3)
      raise Error, "fichier trop volumineux (#{body.bytesize} o > #{max_bytes} o)" if body.bytesize > max_bytes
      body
    end

    private

    attr_reader :token, :version, :base_url, :http

    # Ajoute chaque enfant direct de `block_id` à `acc` en paginant, puis récurse.
    def collect_children(block_id, acc)
      cursor = nil
      loop do
        payload = get_json("blocks/#{block_id}/children", page_size: PAGE_SIZE, start_cursor: cursor)
        results = Array(payload["results"])
        results.each do |block|
          acc << block
          collect_children(block["id"], acc) if block["has_children"] && block["id"].present?
        end
        break unless payload["has_more"]
        cursor = payload["next_cursor"]
        break if cursor.blank?
      end
    end

    def get_json(path, query = {})
      uri = URI.parse("#{base_url}/#{path}")
      params = query.compact
      uri.query = URI.encode_www_form(params) if params.any?
      raw = http_get(uri, headers: notion_headers)
      JSON.parse(raw)
    rescue JSON::ParserError => e
      raise Error, "réponse Notion non-JSON pour #{path} : #{e.message}"
    end

    def notion_headers
      {
        "Authorization" => "Bearer #{token}",
        "Notion-Version" => version,
        "Content-Type" => "application/json"
      }
    end

    def http_get(uri, headers:)
      return http.call(uri, headers) if http

      client = Net::HTTP.new(uri.host, uri.port)
      client.use_ssl = uri.scheme == "https"
      client.read_timeout = READ_TIMEOUT
      client.open_timeout = 15

      request = Net::HTTP::Get.new(uri)
      headers.each { |k, v| request[k] = v }

      response = client.request(request)
      code = response.code.to_i
      # Ne JAMAIS inclure le token ni les en-têtes dans un message d'erreur.
      raise Error, "HTTP #{code} sur #{uri.host}#{uri.path}" unless code.between?(200, 299)
      response.body
    end
  end
end
