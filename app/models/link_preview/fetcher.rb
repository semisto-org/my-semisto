require "net/http"
require "ipaddr"
require "resolv"

# Va chercher une page (ou une image) pour un aperçu de lien (#1445), sans jamais
# devenir une porte vers le réseau interne (SSRF).
#
# Les gardes, toutes ici :
#   · http/https seulement, ports 80 et 443 ;
#   · l'hôte est résolu ICI, et TOUTES ses adresses doivent être publiques —
#     boucle locale, réseaux privés, lien local (169.254, les métadonnées des
#     clouds), CGNAT, multicast et plages réservées sont refusés ;
#   · la connexion se fait sur l'adresse VÉRIFIÉE (`ipaddr=`), pas sur une
#     seconde résolution : un nom qui changerait de réponse entre les deux
#     (« DNS rebinding ») ne passe pas ;
#   · chaque redirection repasse par les mêmes gardes, trois au plus ;
#   · délais courts, corps borné : on lit au plus `max_octets`, puis on coupe ;
#   · un nom hors des limites DNS (253 caractères, 63 par label) est refusé
#     avant toute résolution (CVE-2026-80213, gem resolv : le nom vérifié et
#     celui qui part sur le réseau pouvaient différer au-delà de ces limites).
class LinkPreview::Fetcher
  class Refusal < StandardError; end

  # `charset` : celui que l'en-tête Content-Type annonce, ou nil. Le corps,
  # lui, reste des octets bruts — c'est au lecteur de le décoder.
  AnswerItem = Data.define(:url, :content_type, :corps, :charset) do
    def initialize(url:, content_type:, corps:, charset: nil) = super
  end

  OPENING = 3 # secondes
  READ = 5
  REDIRECTS = 3
  AGENT = "Mozilla/5.0 (compatible; TerranovaBot/1.0; +https://app.semisto.org)".freeze

  MAX_NAME = 253
  LABEL_MAX = 63

  FORBIDDEN = %w[
    0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12
    192.0.0.0/24 192.0.2.0/24 192.168.0.0/16 198.18.0.0/15 198.51.100.0/24
    203.0.113.0/24 224.0.0.0/4 240.0.0.0/4
    ::/128 ::1/128 64:ff9b::/96 100::/64 2001:db8::/32 fc00::/7 fe80::/10 ff00::/8
  ].map { |cidr| IPAddr.new(cidr) }.freeze

  def self.public_address?(ip)
    address = IPAddr.new(ip.to_s)
    address = address.native if address.ipv6? && address.ipv4_mapped?
    FORBIDDEN.none? { |network| network.family == address.family && network.include?(address) }
  rescue IPAddr::InvalidAddressError
    false
  end

  # Le résolveur et le transport sont injectables : les tests n'ont pas de réseau.
  def initialize(resolveur: ->(host) { Resolv.getaddresses(host) }, transport: nil)
    @resolver = resolveur
    @transport = transport || method(:request_query)
  end

  def get(url, accepte:, max_octets:)
    uri = URI.parse(url.to_s)
    (REDIRECTS + 1).times do
      ip = verifier!(uri)
      status, headers, body = @transport.call(uri, ip, max_octets)
      case status
      when 300..399
        raise Refusal, "redirection sans destination" if headers["location"].blank?

        uri = URI.join(uri.to_s, headers["location"].to_s)
      when 200..299
        type = headers["content-type"].to_s.split(";").first.to_s.strip.downcase
        raise Refusal, "type #{type}" unless accepte.call(type)

        charset = headers["content-type"].to_s[/charset\s*=\s*["']?([\w.:-]+)/i, 1]
        return AnswerItem.new(url: uri.to_s, content_type: type, corps: body.to_s.byteslice(0, max_octets), charset: charset)
      else
        raise Refusal, "HTTP #{status}"
      end
    end
    raise Refusal, "trop de redirections"
  rescue URI::Error, SocketError, Timeout::Error, SystemCallError, OpenSSL::SSL::SSLError,
         Net::HTTPBadResponse, Net::ProtocolError, EOFError, IOError => e
    raise Refusal, e.message
  end

  private

  def verifier!(uri)
    raise Refusal, "schéma refusé" unless uri.is_a?(URI::HTTP) && uri.hostname.present?
    raise Refusal, "port refusé" unless [ 80, 443 ].include?(uri.port)
    raise Refusal, "nom d'hôte trop long" unless valid_dns_name?(uri.hostname)

    addresses = literal?(uri.hostname) ? [ uri.hostname ] : Array(@resolver.call(uri.hostname))
    raise Refusal, "hôte introuvable" if addresses.empty?
    raise Refusal, "adresse interne" unless addresses.all? { |ip| self.class.public_address?(ip) }

    addresses.first
  end

  def valid_dns_name?(host)
    host.bytesize <= MAX_NAME && host.split(".").all? { |label| label.bytesize <= LABEL_MAX }
  end

  def literal?(host)
    IPAddr.new(host)
    true
  rescue IPAddr::InvalidAddressError
    false
  end

  # Le vrai transport : GET sur l'adresse vérifiée, l'hôte gardé pour TLS (SNI)
  # et l'en-tête Host. Rend [statut, en-têtes, corps borné].
  def request_query(uri, ip, max_bytes)
    http = Net::HTTP.new(uri.hostname, uri.port)
    http.ipaddr = ip
    http.use_ssl = uri.scheme == "https"
    http.open_timeout = OPENING
    http.read_timeout = READ
    http.ssl_timeout = OPENING
    http.start do
      request = Net::HTTP::Get.new(uri.request_uri, "User-Agent" => AGENT, "Accept" => "text/html,application/xhtml+xml,image/*;q=0.8")
      http.request(request) do |answer|
        body = +""
        if answer.is_a?(Net::HTTPSuccess)
          answer.read_body do |chunk|
            body << chunk
            break if body.bytesize >= max_bytes
          end
        end
        headers = { "location" => answer["location"], "content-type" => answer["content-type"] }
        return [ answer.code.to_i, headers, body ]
      end
    end
  end
end
