# Lit les balises d'une page HTML pour en tirer une carte d'aperçu (#1445) :
# Open Graph d'abord, Twitter Card ensuite, puis `<title>` et la meta
# description. Rien n'est exécuté ni suivi : on lit le `<head>`, c'est tout.
#
# L'encodage se décide ICI, explicitement : les octets bruts donnés à Nokogiri
# sans encodage sont lus en Latin-1 dès que la page ne déclare pas de
# `<meta charset>` — l'en-tête HTTP, lui, n'arrive jamais jusqu'à libxml. D'où
# « conÃ§ois » pour « conçois » (designer.semisto.org, qui ne dit son charset
# que dans l'en-tête). Ordre : en-tête Content-Type, puis `<meta charset>`,
# puis UTF-8 si les octets en sont, sinon Windows-1252.
class LinkPreview::Parser
  TITRE_MAX = 200
  DESCRIPTION_MAX = 300

  def initialize(html, base:, charset: nil)
    octets = html.to_s.b
    @doc = Nokogiri::HTML(octets, nil, self.class.encodage(octets, charset))
    @base = base
  end

  def self.encodage(octets, charset = nil)
    [ charset, octets.byteslice(0, 2048)[/<meta[^>]+charset\s*=\s*["']?([\w.:-]+)/i, 1] ].each do |nom|
      encodage = Encoding.find(nom.to_s.strip) rescue nil
      return encodage.name if encodage && encodage != Encoding::BINARY
    end
    octets.dup.force_encoding(Encoding::UTF_8).valid_encoding? ? "UTF-8" : "Windows-1252"
  end

  def meta
    {
      title: propre(premier("og:title", "twitter:title") || @doc.at_css("title")&.text, TITRE_MAX),
      description: propre(premier("og:description", "twitter:description", "description"), DESCRIPTION_MAX),
      site_name: propre(premier("og:site_name", "application-name"), 80),
      image: image
    }
  end

  private

  def premier(*noms)
    noms.each do |nom|
      noeud = @doc.at_css(%(meta[property="#{nom}"], meta[name="#{nom}"]))
      valeur = noeud&.[]("content").to_s.strip
      return valeur if valeur.present?
    end
    nil
  end

  def image
    brute = premier("og:image:secure_url", "og:image", "twitter:image", "twitter:image:src")
    return nil if brute.blank?

    absolue = URI.join(@base, brute).to_s
    absolue.start_with?("http://", "https://") ? absolue : nil
  rescue URI::Error
    nil
  end

  def propre(texte, max)
    texte = texte.to_s.squish
    texte.present? ? texte.truncate(max) : nil
  end
end
