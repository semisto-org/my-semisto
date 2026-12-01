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
      carte = @transport.call_tool("get_map", { map_id: @map_id })
      strates = Array(carte["palette"]).to_h { |p| [ p["species_id"], p["strata"] ] }
      {
        "id" => carte["id"],
        "name" => carte["name"].to_s,
        "url" => carte["url"],
        "stage" => (carte["stage"] if STAGES.include?(carte["stage"])),
        "area_m2" => carte["area_m2"],
        "updated_at" => carte["updated_at"],
        "boundary" => anneaux(carte["boundary"]),
        "palette" => Array(carte["palette"]).map { |p| p["strata"].presence || "shrub" }.tally,
        "placed" => carte.dig("elements", "by_layer", "plants", "active").to_i,
        "plants" => plantes(strates),
        "water" => eau,
        "offer" => offre(carte["offer"])
      }
    end

    private

    # L'offre de la carte (étape 7 de la refonte, 2026-10-17) : son adresse et
    # la dernière version acceptée, avec son budget et ses heures prévues — ce
    # que le Reporting du projet met face aux heures prestées. Le Designer ne
    # la donne qu'à l'équipe qui la prépare : sans elle, nil.
    def offre(offre)
      return nil unless offre.is_a?(Hash)

      acceptee = offre["accepted"]
      { "url" => offre["url"], "versions" => Array(offre["versions"]).size,
        "accepted" => (acceptee.slice(*OFFER_FIELDS) if acceptee.is_a?(Hash)) }
    end

    # Les anneaux extérieurs d'un Polygon / MultiPolygon, allégés.
    def anneaux(geom)
      return [] unless geom.is_a?(Hash)

      anneaux =
        case geom["type"]
        when "Polygon" then [ geom["coordinates"]&.first ]
        when "MultiPolygon" then Array(geom["coordinates"]).map(&:first)
        else []
        end
      anneaux.compact.map { |a| alleger(a) }
    end

    def plantes(strates)
      points = []
      apres = nil
      while points.size < PLANT_LIMIT
        page = @transport.call_tool("list_features", { map_id: @map_id, layer: "plants", status: "active",
                                                      limit: PAGE, after_id: apres }.compact)
        Array(page["features"]).each do |f|
          point = centre(f["geometry"])
          next unless point

          strate = strates[f.dig("properties", "species_id").to_i] || "shrub"
          points << [ *point, strate ]
        end
        apres = page["next_after_id"]
        break unless apres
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
      pas = (points.size / RING_LIMIT.to_f).ceil.clamp(1, Float::INFINITY)
      echantillon = points.each_slice(pas).map(&:first)
      echantillon << points.last if pas > 1 && points.any?
      echantillon.map { |p| [ p[0].to_f.round(6), p[1].to_f.round(6) ] }
    end
  end
end
