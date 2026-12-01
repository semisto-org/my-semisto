# #751 — LE RELAIS SAME-ORIGIN DES CALQUES WalOnMap.
#
# Le mode offline doit pouvoir mettre en cache les images du Géoportail wallon.
# Deux voies existaient ; celle-ci est la retenue, et voici pourquoi.
#
# La voie écartée — laisser le navigateur chercher `geoservices.wallonie.be` et
# ranger la réponse OPAQUE (cross-origin, sans CORS) dans le Cache API. Elle
# coûte trois choses qu'on ne peut pas payer : une réponse opaque a le statut 0,
# donc le pré-chargement NE PEUT PAS distinguer une tuile obtenue d'une tuile
# refusée — or « signaler clairement un échec partiel » est un critère
# d'acceptation ; Safari facture une réponse opaque au forfait (quelques Mo de
# padding par entrée, quelle que soit sa taille réelle) et le quota d'un iPad
# saute bien avant la fin d'un plan ; enfin la flakiness documentée du service
# public (voir l'en-tête de `WalOnMapClient` : 502/504/timeouts en rafale)
# resterait entièrement à la charge du navigateur, sans reprise.
#
# La voie retenue — un relais par l'app. Le pré-chargement voit de vrais codes
# HTTP, le cache reste same-origin (comptabilité de quota normale), et la
# discipline anti-flakiness de `WalOnMapClient` (timeouts bornés, essais
# multiples) s'applique une fois pour toutes, en un seul endroit. Le relais
# mémorise en prime les octets : deux designers de la même emprise, ou un
# second pré-chargement, ne re-sollicitent pas le Géoportail.
#
# NON-RÉGRESSION ONLINE : la vue continue de servir l'URL DIRECTE du Géoportail
# tant qu'on est en ligne (`href`), et ne porte l'URL du relais qu'en attribut
# `data-offline-src`. Le chemin réseau habituel est intact ; c'est le mode
# offline, et lui seul, qui bascule sur le relais.
#
# La garde d'accès est celle de `concepts#show`, mot pour mot, comme
# `ConceptTilesController` : `require_hub` puis `visible_recording!`. Un
# utilisateur d'un autre hub reçoit un 404.
class ConceptGeoLayersController < ApplicationController
  before_action :require_hub

  # Le relief et l'ortho ne bougent pas d'une semaine à l'autre, et l'URL porte
  # l'emprise : un jour de cache navigateur est prudent et suffisant.
  # `private` — la garde est par utilisateur, aucun cache partagé ne range ça.
  CACHE_CONTROL = "private, max-age=86400".freeze
  SERVER_CACHE_TTL = 7.days
  # Au-delà, on sert sans mémoriser : Solid Cache n'est pas un magasin d'images.
  MAX_CACHEABLE_BYTES = 1_500_000
  OPEN_TIMEOUT = 4
  READ_TIMEOUT = 12
  ATTEMPTS = 3
  SIZE = { width: 1600, height: 900 }.freeze

  def show
    concept = load_concept
    return head :not_found unless concept.geo_anchored? && (bbox = concept.geo_bbox)

    layer = WalOnMapLayers.find(params[:kind])
    # Un calque calculé (les courbes de niveau) n'est pas une image du service :
    # il est dessiné par la vue depuis la grille MNT. Rien à relayer.
    return head :not_found if layer.nil? || layer.service.nil? || layer.computed

    bytes = fetch_image(WalOnMapClient.image_url(layer.key, **bbox, **SIZE))
    return head :bad_gateway if bytes.nil?

    response.headers["Cache-Control"] = CACHE_CONTROL
    send_data bytes, type: "image/png", disposition: "inline"
  end

  private

  def load_concept = visible_recording!("Concept", params[:concept_id]).recordable

  # Le Géoportail rend les armes en rafale (cf. `WalOnMapClient`) : bornes
  # d'attente explicites, trois essais, et un échec est un 502 — jamais un 500,
  # et jamais une page blanche : l'éditeur garde le fond de plan dessous.
  def fetch_image(url)
    key = "walonmap/image/#{Digest::SHA256.hexdigest(url)}"
    cached = Rails.cache.read(key)
    return cached if cached

    bytes = request_image(url)
    return nil if bytes.nil?
    Rails.cache.write(key, bytes, expires_in: SERVER_CACHE_TTL) if bytes.bytesize <= MAX_CACHEABLE_BYTES
    bytes
  end

  def request_image(url)
    uri = URI(url)
    attempt = 0
    begin
      attempt += 1
      response = Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == "https",
                                 open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
        http.request(Net::HTTP::Get.new(uri))
      end
      raise WalOnMapClient::Unavailable, "HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
      response.body
    rescue WalOnMapClient::Unavailable, Net::ReadTimeout, Net::OpenTimeout, Errno::ECONNRESET,
           Errno::ECONNREFUSED, SocketError => e
      if attempt < ATTEMPTS
        sleep(0.3 * attempt)
        retry
      end
      Rails.logger.warn("[ConceptGeoLayers] calque abandonné après #{attempt} essais — #{e.class}")
      nil
    end
  end
end
