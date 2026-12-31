module SemistoDesigner
  # Ce que la tuile a besoin de savoir d'une carte pour la peindre comme la
  # liste « Mes cartes » du Designer : son nom, son étape, sa surface, son
  # contour, sa palette comptée par strate, et une copie légère de ce qui est
  # dessiné (plantes avec leur strate, eau). Bornée, pour que la lecture reste
  # légère sur un grand design.
  class Card
    PLANT_LIMIT = 1500
    PAGE = 500
    WATER_LIMIT = 100
    RING_LIMIT = 400
    STAGES = %w[observe map design plant].freeze
    OFFER_FIELDS = %w[number label note accepted_at total_tvac total_htva hours_min hours_max].freeze

    def self.fetch(map_id, transport: Transport.new) = new(map_id, transport).as_json

    def initialize(map_id, transport)
      @map_id = map_id
      @transport = transport
    end

    def as_json
      card = @transport.call_tool("get_map", { map_id: @map_id })
      layers = Array(card["palette"]).to_h { |p| [ p["species_id"], p["strata"] ] }
      {
        "id" => card["id"],
        "name" => card["name"].to_s,
        "url" => card["url"],
        "stage" => (card["stage"] if STAGES.include?(card["stage"])),
        "area_m2" => card["area_m2"],
        "updated_at" => card["updated_at"],
        "boundary" => anneaux(card["boundary"]),
        "palette" => Array(card["palette"]).map { |p| p["strata"].presence || "shrub" }.tally,
        "placed" => card.dig("elements", "by_layer", "plants", "active").to_i,
        "plants" => plantes(layers),
        "water" => eau,
        "offer" => offre(card["offer"])
      }
    end

    private

    # L'offre de la carte (étape 7 de la refonte, 2026-10-17) : son adresse et
    # la dernière version acceptée, avec son budget et ses heures prévues — ce
    # que le Reporting du projet met face aux heures prestées. Le Designer ne
    # la donne qu'à l'équipe qui la prépare : sans elle, nil.
    def offre(offer)
      return nil unless offer.is_a?(Hash)

      accepted = offer["accepted"]
      { "url" => offer["url"], "versions" => Array(offer["versions"]).size,
        "accepted" => (accepted.slice(*OFFER_FIELDS) if accepted.is_a?(Hash)) }
    end

    # Les anneaux extérieurs d'un Polygon / MultiPolygon, allégés.
    def anneaux(geom)
      return [] unless geom.is_a?(Hash)

      rings =
        case geom["type"]
        when "Polygon" then [ geom["coordinates"]&.first ]
        when "MultiPolygon" then Array(geom["coordinates"]).map(&:first)
        else []
        end
      rings.compact.map { |a| alleger(a) }
    end

    def plantes(layers)
      points = []
      after = nil
      while points.size < PLANT_LIMIT
        page = @transport.call_tool("list_features", { map_id: @map_id, layer: "plants", status: "active",
                                                      limit: PAGE, after_id: after }.compact)
        Array(page["features"]).each do |f|
          point = centre(f["geometry"])
          next unless point

          layer = layers[f.dig("properties", "species_id").to_i] || "shrub"
          points << [ *point, layer ]
        end
        after = page["next_after_id"]
        break unless after
      end
      points.first(PLANT_LIMIT)
    end

    def eau
      page = @transport.call_tool("list_features", { map_id: @map_id, layer: "water", status: "active", limit: WATER_LIMIT })
      Array(page["features"]).filter_map do |f|
        geom = f["geometry"] || {}
        case geom["type"]
        when "Polygon" then { "polygon" => true, "points" => alleger(geom["coordinates"].first) }
        when "LineString" then { "polygon" => false, "points" => alleger(geom["coordinates"]) }
        end
      end
    end

    # Un point par plante : le point lui-même, ou le centre d'une tache.
    def centre(geom)
      return nil unless geom.is_a?(Hash)

      pts =
        case geom["type"]
        when "Point" then [ geom["coordinates"] ]
        when "Polygon" then geom["coordinates"]&.first
        when "LineString" then geom["coordinates"]
        end
      pts = Array(pts).select { |p| p.is_a?(Array) && p.size >= 2 }
      return nil if pts.empty?

      [ (pts.sum { |p| p[0].to_f } / pts.size).round(6), (pts.sum { |p| p[1].to_f } / pts.size).round(6) ]
    end

    def alleger(points)
      points = Array(points).select { |p| p.is_a?(Array) && p.size >= 2 }
      no = (points.size / RING_LIMIT.to_f).ceil.clamp(1, Float::INFINITY)
      sample = points.each_slice(no).map(&:first)
      sample << points.last if no > 1 && points.any?
      sample.map { |p| [ p[0].to_f.round(6), p[1].to_f.round(6) ] }
    end
  end
end
