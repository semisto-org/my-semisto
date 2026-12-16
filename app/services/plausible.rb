# Weekly Academy 2026-12-16 (point 13) : le site semisto.org est suivi par NOTRE
# Plausible (Community Edition, stats.semisto.org, site « semisto.org »). My
# Semisto y lit les visites d'une page et leurs sources par l'API de stats v2
# (`POST /api/v2/query`), et le formulaire public d'inscription y envoie ses
# propres visites (même site, sans cookie) et l'objectif « Inscription ».
#
# Réglages (variables d'environnement, Coolify) :
#   PLAUSIBLE_API_KEY  : clé « Stats API » créée dans stats.semisto.org ; sans
#                        elle, rien n'est lu (`configured?` faux) et l'écran le dit ;
#   PLAUSIBLE_URL      : défaut https://stats.semisto.org ;
#   PLAUSIBLE_SITE_ID  : défaut semisto.org.
#
# Le TUYAU (`transport`) est isolé pour qu'un test le remplace : aucun test
# n'appelle Plausible.
module Plausible
  DEFAULT_URL = "https://stats.semisto.org".freeze
  DEFAULT_SITE_ID = "semisto.org".freeze
  # Le nom de l'objectif à créer à la main dans les réglages du site
  # (Plausible CE n'offre pas l'API des sites).
  REGISTRATION_GOAL = "Inscription".freeze

  class Error < StandardError; end

  class << self
    attr_writer :transport, :tracking

    def url = ENV.fetch("PLAUSIBLE_URL", DEFAULT_URL).to_s.chomp("/")
    def site_id = ENV.fetch("PLAUSIBLE_SITE_ID", DEFAULT_SITE_ID)
    def api_key = ENV["PLAUSIBLE_API_KEY"].presence

    def configured? = api_key.present?

    # Le script de suivi sur les pages publiques d'inscription : en production
    # seulement (pas de visites de dev ni de test dans les stats du site).
    # (`tracking=` force la valeur, pour un test.)
    def tracking?
      return @tracking unless @tracking.nil?

      Rails.env.production? && ENV["PLAUSIBLE_TRACKING"] != "0"
    end

    def script_url = "#{url}/js/script.js"

    def transport
      @transport ||= NetTransport.new
    end

    # Une requête de l'API v2 : `body` sans `site_id` (ajouté ici). Rend le
    # tableau `results` ; lève Plausible::Error sur un refus ou un réseau muet.
    def query(body)
      raise Error, "not_configured" unless configured?

      transport.post_json("#{url}/api/v2/query", body.merge(site_id: site_id), api_key).fetch("results", [])
    end
  end

  class NetTransport
    OPEN_TIMEOUT = 3
    READ_TIMEOUT = 8

    def post_json(endpoint, body, key)
      uri = URI(endpoint)
      request = Net::HTTP::Post.new(uri)
      request["Authorization"] = "Bearer #{key}"
      request["Content-Type"] = "application/json"
      request.body = body.to_json
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                                 open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) { |http| http.request(request) }
      raise Error, "http_#{response.code}" unless response.is_a?(Net::HTTPSuccess)

      JSON.parse(response.body)
    rescue Timeout::Error, SystemCallError, SocketError, OpenSSL::SSL::SSLError, JSON::ParserError => e
      raise Error, e.class.name
    end
  end
end
