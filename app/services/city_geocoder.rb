# 2026-11-04 (Michael) — la position d'un membre sur la carte de l'annuaire se
# calcule TOUTE SEULE depuis sa ville, à l'enregistrement : plus de bouton
# « Géolocaliser » à penser à cliquer. Nominatim (OpenStreetMap), le même
# service que le bouton appelait depuis le navigateur.
#
# Le TUYAU est isolé (`transport`) pour qu'un test le remplace par un double :
# aucun test n'appelle Nominatim. En test, le transport par défaut ne répond
# rien, si bien qu'une ville sans coordonnées reste sans coordonnées.
#
# Un échec (réseau, ville introuvable) ne bloque JAMAIS l'enregistrement : la
# fiche se sauve sans position, et la passe de nuit (MemberGeocodeJob) réessaie.
class CityGeocoder
  ENDPOINT = "https://nominatim.openstreetmap.org/search".freeze
  # Nominatim exige un User-Agent qui nomme l'application (usage policy OSM).
  USER_AGENT = "My Semisto (https://my.semisto.org)".freeze
  OPEN_TIMEOUT = 3
  READ_TIMEOUT = 4

  class NetTransport
    def get_json(params)
      uri = URI(ENDPOINT)
      uri.query = URI.encode_www_form(params)
      request = Net::HTTP::Get.new(uri)
      request["User-Agent"] = USER_AGENT
      request["Accept"] = "application/json"
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true,
                                 open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) { |http| http.request(request) }
      return [] unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    end
  end

  class SilentTransport
    def get_json(_params) = []
  end

  class << self
    attr_writer :transport

    def transport
      @transport ||= Rails.env.test? ? SilentTransport.new : NetTransport.new
    end

    # → [latitude, longitude] (BigDecimal) ou nil.
    def call(query)
      query = query.to_s.strip
      return if query.empty?

      hit = Array(transport.get_json(format: "json", limit: 1, "accept-language": "fr", q: query)).first
      return unless hit.is_a?(Hash) && hit["lat"].present? && hit["lon"].present?

      [ BigDecimal(hit["lat"].to_s).round(6), BigDecimal(hit["lon"].to_s).round(6) ]
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { geocoder: "nominatim" })
      nil
    end
  end
end
