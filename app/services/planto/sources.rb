# ISC-1491 — les sources que Nova lit avant de proposer quoi que ce soit.
#
# Jev ne sait rien d'une plante par lui-même : il juge un TEXTE. La qualité des
# propositions est donc d'abord celle des pages qu'on lui met sous les yeux :
#
# - PFAF (pfaf.org) : une fiche par nom latin, en anglais, qui dit en clair port,
#   hauteur × emprise, feuillage, fertilité, pollinisation, sol, ombre, zone USDA
#   et parties comestibles — exactement les critères de conception ;
# - Wikipédia EN : intro + sections botaniques ;
# - les références déjà posées sur la fiche (Tela Botanica, Wikipédia FR, sites
#   de pépiniéristes…), lues comme pages web.
#
# Kew/POWO est écarté : son API est derrière un défi Cloudflare (mesuré le
# 2026-09-28), un robot n'y passe pas. Une source qui échoue n'arrête jamais les
# autres : elle est notée « indisponible » et la documentation continue.
module Planto
  module Sources
    Page = Data.define(:key, :name, :url, :text)

    USER_AGENT = "Terranova-Semisto/1.0 (+https://app.semisto.org; contact@semisto.org)"
    MAX_CHARS = 12_000
    MAX_BYTES = 3_000_000

    class Unavailable < StandardError; end

    module_function

    # Toutes les sources d'une fiche, dans l'ordre où Nova les lit. Chaque entrée
    # est un lambda : la documentation les appelle une par une pour pouvoir
    # afficher sa progression.
    def for(species)
      list = [ [ "pfaf", "PFAF", -> { pfaf(species.latin_name) } ],
               [ "wikipedia", "Wikipédia (EN)", -> { wikipedia(species.latin_name, "en") } ] ]
      reference_urls(species).each_with_index do |(url, title), i|
        list << [ "reference_#{i}", title, -> { reference(url, title, "reference_#{i}") } ]
      end
      list
    end

    # Références de la fiche qui apportent une page LISIBLE et nouvelle : ni
    # image, ni PDF, ni doublon des deux sources fixes.
    def reference_urls(species, limit: 3)
      species.references.map { |r| [ r.url.to_s.strip, r.title.to_s.strip.presence || host(r.url) ] }
             .reject { |url, _| url.blank? || url !~ %r{\Ahttps?://}i }
             .reject { |url, _| url.match?(/pfaf\.org|en\.wikipedia\.org|wikimedia|commons\.|\.(pdf|jpe?g|png|gif|webp)(\?|\z)/i) }
             .uniq(&:first).first(limit)
    end

    def pfaf(latin_name)
      url = "https://pfaf.org/user/Plant.aspx?LatinName=#{CGI.escape(latin_name.to_s.strip)}"
      doc = Nokogiri::HTML(get(url))
      return nil if doc.at_css("#ContentPlaceHolder1_lbldisplatinname")&.text.to_s.strip.blank?

      # Les <br> de PFAF séparent des blocs (« Edible Parts: Fruit Seed » puis
      # « Edible Uses: … ») : sans eux, les deux se collent en « SeedEdible ».
      doc.css("br").each { |br| br.replace("\n") }
      pick = ->(id) { doc.at_css("#ContentPlaceHolder1_#{id}")&.text.to_s.gsub(/[ \t ]+/, " ").gsub(/\s*\n\s*/, "\n").strip }
      parts = []
      parts << "USDA hardiness zones: #{pick.('lblUSDAhardiness')}." if pick.("lblUSDAhardiness").present?
      parts << pick.("lblPhystatment")
      parts << "Habitats in the garden: #{pick.('lblhabitats')}." if pick.("lblhabitats").present?
      parts << "Natural habitats: #{pick.('txtHabitats')}" if pick.("txtHabitats").present?
      parts << pick.("txtEdibleUses")
      parts << pick.("txtCultivationDetails")
      parts << pick.("txtSpecialUses")
      text = clean(parts.compact_blank.join("\n"))
      text.present? ? Page.new(key: "pfaf", name: "PFAF", url: url, text: text) : nil
    end

    KEEP_SECTIONS = /descri|morpho|character|cultiv|grow|ecolog|habitat|distribut|pollinat|reproduc|flower|fruit|uses|edib|hardi|propag|habit|culture|usage|biolog|écolog|habitat/i
    # « In popular culture », « In art », « Etymology »… : du texte sur la plante, pas sur ses caractères.
    SKIP_SECTIONS = /popular|in art|literat|film|music|myth|folklore|symbol|etymolog|references|see also|external|further reading/i

    # Le texte brut de l'article (API d'extraits), réduit à l'introduction et aux
    # sections botaniques : Jev perd en justesse quand l'état grossit de texte
    # sans rapport avec la question (docs TypeSafe, « jaggedness »).
    def wikipedia(title, lang, key: "wikipedia", name: nil)
      query = URI.encode_www_form(action: "query", prop: "extracts", explaintext: 1, redirects: 1,
                                  format: "json", titles: title)
      data = JSON.parse(get("https://#{lang}.wikipedia.org/w/api.php?#{query}"))
      page = data.dig("query", "pages")&.values&.first
      return nil if page.nil? || page.key?("missing") || page["extract"].to_s.length < 200

      parts = page["extract"].split(/^(==+ .+ ==+)$/)
      kept = [ parts.shift.to_s ]
      parts.each_slice(2) do |heading, body|
        heading = heading.to_s
        kept << "#{heading.delete('=').strip}.\n#{body}" if heading.match?(KEEP_SECTIONS) && !heading.match?(SKIP_SECTIONS)
      end
      url = "https://#{lang}.wikipedia.org/wiki/#{ERB::Util.url_encode(page['title'].tr(' ', '_'))}"
      Page.new(key: key, name: name || "Wikipédia (#{lang.upcase})", url: url, text: clean(kept.join("\n")))
    end

    def reference(url, title, key)
      if (m = url.match(%r{\Ahttps?://(\w+)\.wikipedia\.org/wiki/([^?#]+)}i))
        return wikipedia(CGI.unescape(m[2]).tr("_", " "), m[1], key: key, name: title)
      end

      doc = Nokogiri::HTML(get(url))
      doc.css("script, style, noscript, nav, header, footer, aside, form, svg").remove
      node = doc.at_css("main") || doc.at_css("article") || doc.at_css("#content") || doc.at_css("body")
      text = clean(node&.text.to_s)
      text.length >= 200 ? Page.new(key: key, name: title, url: url, text: text) : nil
    end

    def clean(text) = text.to_s.gsub(/\[\d+(?:,\s*\d+)*\]|\[K\]/, "").gsub(/([.!?])(?:\s*\.(?!\.))+/, "\\1").gsub(/[ \t]+/, " ").gsub(/\n\s*\n+/, "\n").strip[0, MAX_CHARS]

    def host(url) = URI(url).host rescue url

    # GET borné : délais courts, 3 redirections au plus, corps plafonné.
    def get(url, redirects: 3)
      uri = URI(url)
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 8, read_timeout: 15) do |http|
        http.request(Net::HTTP::Get.new(uri, "User-Agent" => USER_AGENT, "Accept-Language" => "en,fr;q=0.8"))
      end
      case response
      when Net::HTTPRedirection
        raise Unavailable, "trop de redirections" if redirects.zero?

        get(URI.join(url, response["location"]).to_s, redirects: redirects - 1)
      when Net::HTTPSuccess
        body = response.body.to_s
        raise Unavailable, "page trop lourde" if body.bytesize > MAX_BYTES

        body.force_encoding(Encoding::UTF_8).scrub
      else
        raise Unavailable, "HTTP #{response.code}"
      end
    rescue URI::InvalidURIError, SocketError, Timeout::Error, Errno::ECONNREFUSED, Errno::ECONNRESET, OpenSSL::SSL::SSLError => e
      raise Unavailable, e.class.name.demodulize
    end
  end
end
