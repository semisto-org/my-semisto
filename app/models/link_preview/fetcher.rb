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
  class Refus < StandardError; end

  # `charset` : celui que l'en-tête Content-Type annonce, ou nil. Le corps,
  # lui, reste des octets bruts — c'est au lecteur de le décoder.
  Reponse = Data.define(:url, :content_type, :corps, :charset) do
    def initialize(url:, content_type:, corps:, charset: nil) = super
  end

  OUVERTURE = 3 # secondes
  LECTURE = 5
  REDIRECTIONS = 3
  AGENT = "Mozilla/5.0 (compatible; TerranovaBot/1.0; +https://app.semisto.org)".freeze

  NOM_MAX = 253
  LABEL_MAX = 63

  INTERDITS = %w[
    0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12
    192.0.0.0/24 192.0.2.0/24 192.168.0.0/16 198.18.0.0/15 198.51.100.0/24
    203.0.113.0/24 224.0.0.0/4 240.0.0.0/4
    ::/128 ::1/128 64:ff9b::/96 100::/64 2001:db8::/32 fc00::/7 fe80::/10 ff00::/8
  ].map { |cidr| IPAddr.new(cidr) }.freeze

  def self.adresse_publique?(ip)
    adresse = IPAddr.new(ip.to_s)
    adresse = adresse.native if adresse.ipv6? && adresse.ipv4_mapped?
    INTERDITS.none? { |reseau| reseau.family == adresse.family && reseau.include?(adresse) }
  rescue IPAddr::InvalidAddressError
    false
  end

  # Le résolveur et le transport sont injectables : les tests n'ont pas de réseau.
  def initialize(resolveur: ->(hote) { Resolv.getaddresses(hote) }, transport: nil)
    @resolveur = resolveur
    @transport = transport || method(:requete)
  end

  def get(url, accepte:, max_octets:)
    uri = URI.parse(url.to_s)
    (REDIRECTIONS + 1).times do
      ip = verifier!(uri)
      statut, entetes, corps = @transport.call(uri, ip, max_octets)
      case statut
      when 300..399
        raise Refus, "redirection sans destination" if entetes["location"].blank?

        uri = URI.join(uri.to_s, entetes["location"].to_s)
      when 200..299
        type = entetes["content-type"].to_s.split(";").first.to_s.strip.downcase
        raise Refus, "type #{type}" unless accepte.call(type)

        charset = entetes["content-type"].to_s[/charset\s*=\s*["']?([\w.:-]+)/i, 1]
        return Reponse.new(url: uri.to_s, content_type: type, corps: corps.to_s.byteslice(0, max_octets), charset: charset)
      else
        raise Refus, "HTTP #{statut}"
      end
    end
    raise Refus, "trop de redirections"
  rescue URI::Error, SocketError, Timeout::Error, SystemCallError, OpenSSL::SSL::SSLError,
         Net::HTTPBadResponse, Net::ProtocolError, EOFError, IOError => e
    raise Refus, e.message
  end

  private

  def verifier!(uri)
    raise Refus, "schéma refusé" unless uri.is_a?(URI::HTTP) && uri.hostname.present?
    raise Refus, "port refusé" unless [ 80, 443 ].include?(uri.port)
    raise Refus, "nom d'hôte trop long" unless nom_dns_valide?(uri.hostname)

    adresses = litterale?(uri.hostname) ? [ uri.hostname ] : Array(@resolveur.call(uri.hostname))
    raise Refus, "hôte introuvable" if adresses.empty?
    raise Refus, "adresse interne" unless adresses.all? { |ip| self.class.adresse_publique?(ip) }

    adresses.first
  end

  def nom_dns_valide?(hote)
    hote.bytesize <= NOM_MAX && hote.split(".").all? { |label| label.bytesize <= LABEL_MAX }
  end

  def litterale?(hote)
    IPAddr.new(hote)
    true
  rescue IPAddr::InvalidAddressError
    false
  end

  # Le vrai transport : GET sur l'adresse vérifiée, l'hôte gardé pour TLS (SNI)
  # et l'en-tête Host. Rend [statut, en-têtes, corps borné].
  def requete(uri, ip, max_octets)
    http = Net::HTTP.new(uri.hostname, uri.port)
    http.ipaddr = ip
    http.use_ssl = uri.scheme == "https"
    http.open_timeout = OUVERTURE
    http.read_timeout = LECTURE
    http.ssl_timeout = OUVERTURE
    http.start do
      demande = Net::HTTP::Get.new(uri.request_uri, "User-Agent" => AGENT, "Accept" => "text/html,application/xhtml+xml,image/*;q=0.8")
      http.request(demande) do |reponse|
        corps = +""
        if reponse.is_a?(Net::HTTPSuccess)
          reponse.read_body do |morceau|
            corps << morceau
            break if corps.bytesize >= max_octets
          end
        end
        entetes = { "location" => reponse["location"], "content-type" => reponse["content-type"] }
        return [ reponse.code.to_i, entetes, corps ]
      end
    end
  end
end
