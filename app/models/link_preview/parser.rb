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
  MAX_TITLE = 200
  DESCRIPTION_MAX = 300

  def initialize(html, base:, charset: nil)
    bytes = html.to_s.b
    @doc = Nokogiri::HTML(bytes, nil, self.class.encoding(bytes, charset))
    @base = base
  end

  def self.encoding(bytes, charset = nil)
    [ charset, bytes.byteslice(0, 2048)[/<meta[^>]+charset\s*=\s*["']?([\w.:-]+)/i, 1] ].each do |name|
      encoding = Encoding.find(name.to_s.strip) rescue nil
      return encoding.name if encoding && encoding != Encoding::BINARY
    end
    bytes.dup.force_encoding(Encoding::UTF_8).valid_encoding? ? "UTF-8" : "Windows-1252"
  end

  def meta
    {
      title: propre(premier("og:title", "twitter:title") || @doc.at_css("title")&.text, MAX_TITLE),
      description: propre(premier("og:description", "twitter:description", "description"), DESCRIPTION_MAX),
      site_name: propre(premier("og:site_name", "application-name"), 80),
      image: image
    }
  end

  private

  def premier(*names)
    names.each do |name|
      node = @doc.at_css(%(meta[property="#{name}"], meta[name="#{name}"]))
      value = node&.[]("content").to_s.strip
      return value if value.present?
    end
    nil
  end

  def image
    raw = premier("og:image:secure_url", "og:image", "twitter:image", "twitter:image:src")
    return nil if raw.blank?

    absolute = URI.join(@base, raw).to_s
    absolute.start_with?("http://", "https://") ? absolute : nil
  rescue URI::Error
    nil
  end

  def propre(text, max)
    text = text.to_s.squish
    text.present? ? text.truncate(max) : nil
  end
end
