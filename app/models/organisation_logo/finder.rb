# Finds the logo on an organisation's website, the way someone would: the one it
# declares, the one at the top of its home page, else the icon of its site.
class OrganisationLogo::Finder
  MAX_PAGE_BYTES = 3.megabytes
  MAX_PICTURE_BYTES = 5.megabytes
  # How many pictures we ask the site for, and for how long, before giving up.
  MAX_TRIES = 8
  TIME_LIMIT = 25 # seconds

  Candidate = Data.define(:score, :url, :bytes) do
    def initialize(score:, url: nil, bytes: nil) = super
  end

  WORDS = /logo|brand(?!ing)/i
  # Logos that are not the organisation's: its partners, its networks, its payments.
  OTHERS = /partn|sponsor|soutien|footer|client|reference|facebook|instagram|linkedin|youtube|twitter|payment|paypal|visa|mastercard|cookie|flag|avatar|carousel|slider|swiper|trust|certif|logos/i
  # The picture of a shared link, declared as a logo by lazy sites.
  SHARED = /opengraph|social|share|(?:\A|[^a-z])og(?:[^a-z]|\z)/i
  HEADER = "header, nav, [role=banner], #header, .header, .site-header, .navbar, [class*=header], [id*=header]".freeze

  def self.picture?(type) = type.start_with?("image/") || type.in?(%w[application/octet-stream binary/octet-stream])

  def initialize(fetcher: OrganisationLogo.fetcher)
    @fetcher = fetcher
  end

  # The PNG of the logo, or nil.
  def call(site)
    @deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + TIME_LIMIT
    page = home_page(site) or return
    fallback = nil
    candidates(page).first(MAX_TRIES).each do |candidate|
      break if Process.clock_gettime(Process::CLOCK_MONOTONIC) > @deadline

      picture = read(candidate) or next
      return picture.to_png unless picture.light?

      fallback ||= picture
    end
    fallback&.to_png
  end

  # Best first, each address once.
  def candidates(page)
    html = page.corps.b
    html = html.force_encoding(LinkPreview::Parser.encoding(html, page.charset)).encode("UTF-8", invalid: :replace, undef: :replace)
    doc = Nokogiri::HTML5(html, max_tree_depth: 1000)
    base = absolute(page.url, doc.at_css("base[href]")&.[]("href")) || page.url
    (declared(doc) + pictures(doc) + drawings(doc) + icons(doc) + [ Candidate.new(score: 5, url: "/favicon.ico") ])
      .filter_map { |c| c.bytes ? c : (url = absolute(base, c.url)) && c.with(url: url) }
      .sort_by.with_index { |c, i| [ -c.score, i ] }
      .uniq { |c| c.url || c.bytes }
  end

  private

  def home_page(site)
    [ site, with_www(site), site.sub(/\Ahttps:/, "http:") ].compact.uniq.each do |url|
      return @fetcher.get(url, accepte: ->(type) { type.in?(%w[text/html application/xhtml+xml]) }, max_octets: MAX_PAGE_BYTES)
    rescue LinkPreview::Fetcher::Refusal
      next
    end
    nil
  end

  def with_www(site)
    uri = URI.parse(site)
    return if uri.host.to_s.start_with?("www.")

    uri.host = "www.#{uri.host}"
    uri.to_s
  rescue URI::Error
    nil
  end

  def read(candidate)
    bytes = candidate.bytes || @fetcher.get(candidate.url, accepte: ->(type) { self.class.picture?(type) }, max_octets: MAX_PICTURE_BYTES).corps
    picture = OrganisationLogo::Picture.new(bytes)
    # A small icon, enlarged, is worse than the organisation's initials.
    picture if candidate.score > 60 || [ picture.width, picture.height ].max >= 48
  rescue LinkPreview::Fetcher::Refusal, OrganisationLogo::Unreadable
    nil
  end

  # schema.org: the site says « this is my logo ».
  def declared(doc)
    urls = doc.css('script[type="application/ld+json"]').first(10).flat_map do |script|
      logos_in(JSON.parse(script.text))
    rescue JSON::ParserError
      []
    end
    urls.grep_v(SHARED).map { |url| Candidate.new(score: 90, url: url) }
  end

  def logos_in(node, depth = 0)
    return [] if depth > 6

    case node
    when Array then node.flat_map { |n| logos_in(n, depth + 1) }
    when Hash
      # The publisher of an article may be the platform, not the organisation.
      logo = node["logo"]
      logo = logo.first if logo.is_a?(Array)
      logo = logo["url"] || logo["contentUrl"] if logo.is_a?(Hash)
      [ (logo if logo.is_a?(String)) ].compact + node.except("logo").values.flat_map { |n| logos_in(n, depth + 1) }
    else []
    end
  end

  def pictures(doc)
    heads = headers(doc)
    doc.css("img").first(80).filter_map do |img|
      url = source(img) or next
      own = [ url.split("?").first, img["alt"], img["class"], img["id"], img["title"] ].join(" ")
      around = parents(img).first(4).map { |a| "#{a["class"]} #{a["id"]}" }.join(" ")
      next if own.match?(OTHERS) || parents(img).any? { |a| a.name == "footer" }

      header = inside?(img, heads)
      home = home_link?(img)
      marked = own.match?(WORDS)
      score = 0
      score += 40 if marked
      score += 25 if around.match?(WORDS)
      score += 30 if header
      score += 25 if home
      # Called a logo, but neither at the top nor a way home: whose is it? The icon
      # of the site goes first.
      score = 42 if marked && !header && !home
      Candidate.new(score: [ score, 100 ].min, url: url) if score >= 55 || (marked && !around.match?(OTHERS))
    end
  end

  # A logo drawn in the page itself.
  def drawings(doc)
    heads = headers(doc)
    doc.css("svg").first(40).filter_map do |svg|
      around = [ svg, *parents(svg).first(3) ].map { |n| "#{n["class"]} #{n["id"]} #{n["aria-label"]}" }.join(" ")
      next unless svg["viewbox"] || svg["viewBox"]
      next unless (around.match?(WORDS) || home_link?(svg)) && inside?(svg, heads) && svg.css("use, image").empty?

      svg["xmlns"] ||= "http://www.w3.org/2000/svg"
      svg["viewBox"] ||= svg["viewbox"]
      Candidate.new(score: 65, bytes: svg.to_xml)
    end
  end

  def icons(doc)
    doc.css("link[rel][href]").filter_map do |link|
      rel = link["rel"].to_s.downcase
      size = link["sizes"].to_s[/\d+/].to_i
      score =
        if rel.include?("apple-touch-icon") then 45
        elsif rel.include?("mask-icon") || !rel.split.include?("icon") then nil
        elsif link["type"] == "image/svg+xml" || link["href"].match?(/\.svg(\?|\z)/i) then 40
        else 10 + (size.clamp(0, 256) / 10)
        end
      Candidate.new(score: score, url: link["href"]) if score
    end
  end

  # Nokogiri's `ancestors(selector)` and `matches?` search the whole page again for
  # each parent of each picture: seconds on a long page. We ask once, then climb.
  def headers(doc) = doc.css(HEADER).to_set(&:pointer_id)

  def inside?(node, seats) = parents(node).any? { |a| seats.include?(a.pointer_id) }

  def parents(node)
    Enumerator.produce(node.parent) { |n| n.parent }.lazy.take_while { |n| n&.element? }
  end

  def home_link?(node)
    link = parents(node).find { |a| a.name == "a" } or return false
    path = begin
      URI.parse(link["href"].to_s.strip).path.to_s
    rescue URI::Error
      return false
    end
    path.match?(%r{\A/?(?:index\.\w+|home|accueil|[a-z]{2})?/?\z}i) && !link["href"].to_s.start_with?("#", "mailto:", "tel:")
  end

  # Lazy pictures keep their address elsewhere than in `src`.
  def source(img)
    [ img["data-src"], img["data-lazy-src"], img["data-original"], img["src"], (img["srcset"] || img["data-srcset"]).to_s.split(",").last.to_s.strip.split.first ]
      .find { |url| url.present? && !url.start_with?("data:") }
  end

  def absolute(base, url)
    return if url.blank? || url.start_with?("data:")

    uri = URI.join(base, url.strip.gsub(" ", "%20"))
    uri.to_s if uri.is_a?(URI::HTTP)
  rescue URI::Error
    nil
  end
end
