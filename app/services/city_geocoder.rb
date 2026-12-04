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

    # Les seuls types de lieu acceptés pour le point d'une COMMUNE : un lieu
    # habité ou un quartier (Louvain-la-Neuve est un `city_district`, Salzinnes
    # un `suburb`), jamais une rue, un bâtiment ou une adresse.
    AREA_TYPES = %w[city town village municipality hamlet city_district suburb borough quarter].freeze
    # Le lieu dont un résultat refusé fait partie, du plus précis au plus large.
    PARENT_AREA_KEYS = %w[municipality town city].freeze
    # Les pays de l'association : une commune se cherche d'abord là.
    COUNTRY_CODES = "be,fr,lu,nl,de,ch".freeze
    # Entre deux requêtes d'une même commune : la règle de Nominatim (1/s).
    attr_writer :pause

    def pause = @pause ||= Rails.env.test? ? 0 : 1.1

    # Le point d'une COMMUNE (carte de l'annuaire, `CommunePosition`). Un
    # résultat n'est accepté que si Nominatim le classe comme un lieu habité ou
    # un quartier (`AREA_TYPES`) ; une rue ou une maison ne donne jamais son
    # propre point :
    #   1. recherche parmi les lieux habités (`featureType=settlement`) ;
    #   2. sinon recherche libre (un quartier n'est pas un « settlement ») ;
    #   3. un résultat refusé qui appartient à une commune (`addressdetails`)
    #      donne le point de CETTE commune, cherchée comme lieu habité.
    # Au plus trois requêtes, espacées de `pause`. → [latitude, longitude] ou nil.
    def settlement(query, fallback: true)
      query = query.to_s.strip
      return if query.empty?

      hit = area_search(query, featureType: "settlement")
      return point(hit) if area?(hit)
      return unless fallback

      sleep pause if pause.positive?
      hit = area_search(query)
      return point(hit) if area?(hit)

      parent = hit.is_a?(Hash) && hit["address"].is_a?(Hash) ? hit["address"].values_at(*PARENT_AREA_KEYS).compact_blank.first : nil
      parent = I18n.transliterate(parent).downcase.squish if parent
      return if parent.nil? || parent == I18n.transliterate(query).downcase.squish

      sleep pause if pause.positive?
      settlement(parent, fallback: false)
    rescue StandardError => e
      Rails.error.report(e, handled: true, context: { geocoder: "nominatim", kind: "settlement" })
      nil
    end

    # La position d'un MEMBRE (son profil) : la ville telle qu'il l'a saisie.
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

    private

    def area_search(query, **extra)
      Array(transport.get_json(format: "jsonv2", limit: 1, "accept-language": "fr", addressdetails: 1,
                               countrycodes: COUNTRY_CODES, q: query, **extra)).first
    end

    def area?(hit) = hit.is_a?(Hash) && AREA_TYPES.include?(hit["addresstype"].to_s) && hit["lat"].present? && hit["lon"].present?

    def point(hit) = [ BigDecimal(hit["lat"].to_s).round(6), BigDecimal(hit["lon"].to_s).round(6) ]
  end
end
