module Academio
  # Weekly Academy 2026-12-16 (point 13) : LA page de semisto.org qui présente
  # une session, pour en lire les visites dans Plausible.
  #
  # Personne n'a à la renseigner : la page est celle dont le bouton d'inscription
  # pointe vers le formulaire de LA session (`…/inscription/<jeton>` ou
  # `…/registration/<jeton>`). On parcourt donc les pages « formations » du plan
  # du site (sitemap) une fois toutes les 6 heures, et on retient, pour chaque
  # jeton, la page et ses traductions (`<link rel="alternate" hreflang>`), parce
  # qu'une même activité a sa page dans les cinq langues du site.
  #
  # À défaut (la page n'existe pas encore, le lien n'y est pas), la page
  # renseignée sur le type d'activité (`TrainingType#website_url`) fait foi.
  #
  # Le tuyau (`transport`) est isolé : en test, il ne répond rien.
  class SemistoOrgPage
    SITE = "https://www.semisto.org".freeze
    # Les pages qui présentent une activité, dans la langue de référence.
    SECTION = %r{\Ahttps?://(?:www\.)?semisto\.org/fr/formations/}
    REGISTRATION_LINK = %r{(?:my|app)\.semisto\.org/(?:inscription|registration)/([A-Za-z0-9_-]+)}
    ALTERNATE = /<link[^>]+rel="alternate"[^>]*>/
    CACHE_KEY = "academio/semisto_org_pages/v1".freeze
    CACHE_TTL = 6.hours
    MAX_PAGES = 60

    Page = Data.define(:url, :paths, :found_by) do
      def to_h = { url: url, paths: paths, found_by: found_by }
    end

    class NetTransport
      OPEN_TIMEOUT = 3
      READ_TIMEOUT = 5

      def get(url)
        uri = URI(url)
        request = Net::HTTP::Get.new(uri)
        request["User-Agent"] = "My Semisto (https://my.semisto.org)"
        response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                                   open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) { |http| http.request(request) }
        response.is_a?(Net::HTTPSuccess) ? response.body.to_s.force_encoding(Encoding::UTF_8) : nil
      rescue Timeout::Error, SystemCallError, SocketError, OpenSSL::SSL::SSLError
        nil
      end
    end

    class SilentTransport
      def get(_url) = nil
    end

    class << self
      attr_writer :transport

      def transport
        @transport ||= Rails.env.test? ? SilentTransport.new : NetTransport.new
      end

      # → Page ou nil.
      def for(list)
        token = list.registration_token.presence
        if token && (hit = index[token])
          return Page.new(url: hit["url"], paths: hit["paths"], found_by: "link")
        end

        fallback(list.activity&.training_type&.website_url)
      end

      # { jeton => { "url", "paths" } }, gardé 6 heures. Un site muet ne met
      # rien en cache : on réessaiera au prochain affichage.
      def index
        cached = Rails.cache.read(CACHE_KEY)
        return cached if cached

        built = build_index
        Rails.cache.write(CACHE_KEY, built, expires_in: CACHE_TTL) if built
        built || {}
      end

      def reset! = Rails.cache.delete(CACHE_KEY)

      private

      def build_index
        urls = page_urls
        return nil if urls.nil?

        urls.first(MAX_PAGES).each_with_object({}) do |url, map|
          html = transport.get(url)
          next if html.blank?

          entry = { "url" => url, "paths" => paths_of(url, html) }
          html.scan(REGISTRATION_LINK).flatten.uniq.each { |token| map[token] ||= entry }
        end
      end

      # Les pages « formations » du plan du site (index de sitemaps ou sitemap
      # simple). nil si le site ne répond pas.
      def page_urls
        root = transport.get("#{SITE}/sitemap-index.xml") || transport.get("#{SITE}/sitemap.xml")
        return nil if root.blank?

        locs = locs(root)
        sitemaps, pages = locs.partition { |loc| loc.end_with?(".xml") }
        pages += sitemaps.flat_map { |loc| locs(transport.get(loc).to_s) }
        pages.grep(SECTION).uniq
      end

      def locs(xml) = xml.scan(%r{<loc>\s*([^<\s]+)\s*</loc>}).flatten.map { |u| CGI.unescapeHTML(u) }

      # Le chemin de la page et ceux de ses traductions.
      def paths_of(url, html)
        alternates = html.scan(ALTERNATE).filter_map do |tag|
          next unless tag.include?("hreflang")

          tag[/href="([^"]+)"/, 1]
        end
        ([ url ] + alternates).filter_map { |u| path(u) }.uniq
      end

      def path(url)
        uri = URI(url)
        return nil unless uri.host.to_s.end_with?("semisto.org") && uri.path.present?

        uri.path.chomp("/").presence || "/"
      rescue URI::InvalidURIError
        nil
      end

      def fallback(url)
        url = url.to_s.strip
        return nil unless url.match?(%r{\Ahttps?://(?:www\.)?semisto\.org/.+})

        paths = Rails.cache.fetch("#{CACHE_KEY}/type/#{Digest::SHA256.hexdigest(url)}", expires_in: CACHE_TTL) do
          html = transport.get(url)
          html.present? ? paths_of(url, html) : [ path(url) ].compact
        end
        Page.new(url: url, paths: paths, found_by: "type")
      end
    end
  end
end
