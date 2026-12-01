# 7b.4-V1.x T6 (ISC-525→527, PRD §6.6) — la vue Temporelle : « voir le jardin
# pousser de l'année 1 à l'horizon ». Rien ne se saisit ici : TOUT est calculé
# depuis les patches réels (composition, densités, surfaces) et le catalogue.
#
# PARTAGE DES RÔLES, décidé pour qu'il n'y ait qu'une vérité : le serveur
# précalcule TOUS LES NOMBRES AFFICHÉS, image par image (pas de 0,25 an, comme
# le curseur), et les envoie en tableaux. Le navigateur n'a qu'un seul calcul à
# faire — le RAYON d'un disque de canopée, qui est de la géométrie d'affichage.
# Sans ça, le modèle de croissance vivrait en double (Ruby + JS) et les deux
# copies divergeraient au premier ajustement.
class TemporalScene
  STEP = 0.25
  HORIZONS = [ 10, 15, 25 ].freeze
  # Les strates dont les specimens portent une canopée à dessiner sur le plan.
  CANOPY_STRATA = %w[canopy sub_canopy shrub].freeze
  # « Strates basses » ombragées par celles du dessus (encart d'insight).
  LOW_STRATA = %w[herbaceous ground_cover root].freeze
  SHADING_STRATA = %w[canopy sub_canopy].freeze

  attr_reader :horizon, :patches, :concept

  def initialize(concept:, patch_recordings:, items_by_patch:, markers_by_patch: {}, horizon: 15,
                 planted_on: nil, plant_records: [])
    @concept = concept
    @patch_recordings = patch_recordings
    @items_by_patch = items_by_patch
    @markers_by_patch = markers_by_patch
    @horizon = HORIZONS.include?(horizon.to_i) ? horizon.to_i : 15
    @planted_on = planted_on
    @plant_records = plant_records
  end

  def frames = @frames ||= (0..(horizon / STEP).to_i).map { |i| (i * STEP).round(2) }

  # Le payload complet servi au navigateur (JSON).
  def to_payload
    {
      horizon: horizon, step: STEP, frames: frames,
      # Largeur réelle de la scène (m) : le navigateur en déduit l'échelle
      # des disques. Codée en dur, elle mentait sur toute scène ≠ 40 m.
      scene_width_m: @concept.width_m&.to_f,
      patches: patch_payloads,
      global_cover: frames.map { |y| global_cover_at(y) },
      strata_fill: strata_fill_series,
      shading: frames.map { |y| shading_at(y) },
      milestones: milestones,
      production_total: production_species.size,
      production_reached: frames.map { |y| production_species.count { |s| s[:year] <= y } },
      markers: marker_payloads,
      profile: profile_payload,
      # ISC-536 (D4) — le relief LiDAR mis en cache par T8b, tel quel : la 3D
      # légère l'extrude, elle ne le recalcule pas.
      relief: @concept.geo["grid"],
      max_height_m: max_height_m,
      indicative: indicative?,
      # ISC-534 — l'ancrage sur le réel. `current_year` place le curseur là où
      # le jardin en EST vraiment ; le registre dit ce qu'on y observe. Sans
      # date de plantation, tout ceci est nil : la vue reste une simulation,
      # et elle ne prétend pas autre chose.
      planted_on: @planted_on,
      current_year: current_year,
      observed: observed
    }
  end

  # Vrai dès qu'UNE valeur de croissance vient d'un défaut : la simulation
  # entière se déclare alors indicative (elle l'est de toute façon, mais ceci
  # dit à l'écran qu'elle repose sur des hypothèses, pas sur des mesures).
  def indicative? = specimens.any? { |s| s[:indicative] }

  # L'âge réel du jardin, en années décimales, borné à l'horizon.
  def current_year
    return nil if @planted_on.blank?
    ((Date.current - @planted_on).to_f / 365.25).clamp(0, horizon).round(2)
  end

  # Ce que le REGISTRE observe, face à ce que le plan prévoyait. C'est l'écart
  # qui informe : « 40 plantées sur 52 prévues, 3 mortes ».
  def observed
    return nil if @plant_records.empty?
    vivantes = @plant_records.count { |r| r.status == "alive" }
    { recorded: @plant_records.size, alive: vivantes,
      lost: @plant_records.count { |r| %w[dead replaced].include?(r.status) },
      planned: specimens.sum { |s| s[:quantity] } }
  end

  def max_height_m
    hauteurs = specimens.map { |s| s[:height_m] }.compact
    [ hauteurs.max.to_f.ceil, 4 ].max
  end

  # ── Les specimens, dénormalisés une fois ──────────────────────────────────
  # Un specimen = une ligne de composition (quantité) dans un patch, augmentée
  # de ce que Planto sait de la plante et de ce que PlantGrowth en déduit.
  def specimens
    @specimens ||= @patch_recordings.flat_map do |patch_recording|
      patch = patch_recording.recordable
      area = patch.area_m2.to_f
      Array(@items_by_patch[patch_recording.id]).filter_map do |item_recording|
        line = item_recording.recordable
        item = line.palette_item
        next if item.nil? || line.quantity.to_i <= 0

        species = item.respond_to?(:species) ? item.species : nil
        variety = item.respond_to?(:variety) ? item.variety : nil
        strata = item.strata.to_s
        maturity = PlantGrowth.maturity(strata: strata, species: species, variety: variety)
        production = PlantGrowth.production_start(strata: strata, species: species, variety: variety)

        {
          patch_id: patch_recording.id, name: item.display_name, strata: strata,
          quantity: line.quantity.to_i,
          density: area.positive? ? (line.quantity.to_f / area) : 0.0,
          maturity_years: maturity.years, production_year: production.years,
          spread_m: PlantGrowth.adult_spread_m(strata: strata, species: species),
          height_m: PlantGrowth.adult_height_m(strata: strata, species: species),
          indicative: maturity.indicative? || production.indicative?
        }
      end
    end
  end

  private

  # La coupe d'élévation : une silhouette par ESPÈCE portant une hauteur, la
  # plus haute à gauche. Dédoublonnée (une espèce plantée dans trois patches
  # n'est dessinée qu'une fois) et bornée : au-delà d'une douzaine de
  # silhouettes, la coupe devient illisible et ne dit plus rien.
  PROFILE_LIMIT = 12

  def profile_payload
    specimens.select { |s| s[:height_m].to_f.positive? }
             .group_by { |s| s[:name] }
             .map { |_name, group| group.max_by { |s| s[:height_m] } }
             .sort_by { |s| -s[:height_m] }
             .first(PROFILE_LIMIT)
             .map { |s| s.slice(:name, :strata, :height_m, :spread_m, :maturity_years) }
  end

  def patch_payloads
    @patch_recordings.map do |recording|
      patch = recording.recordable
      mine = specimens.select { |s| s[:patch_id] == recording.id }
      covers = frames.map { |y| GrowthModel.patch_cover(year: y, specimens: mine) }
      {
        id: recording.id, name: patch.name.presence || recording.title, color: patch.color,
        vertices: patch.vertices, area_m2: patch.area_m2,
        cover: covers.map { |c| GrowthModel.cover_percent(c) },
        state: covers.map { |c| GrowthModel.cover_state(c) }
      }
    end
  end

  # Les disques du plan : un par marqueur placé, dimensionné par SON specimen.
  # Un patch sans marqueurs placés n'a pas de disques — on ne fabrique pas des
  # positions qui n'ont pas été décidées.
  def marker_payloads
    @patch_recordings.flat_map do |patch_recording|
      mine = specimens.select { |s| s[:patch_id] == patch_recording.id }
      Array(@markers_by_patch[patch_recording.id]).filter_map do |marker_recording|
        marker = marker_recording.recordable
        specimen = mine.find { |s| s[:name] == marker.species_name } || mine.first
        next if specimen.nil? || !CANOPY_STRATA.include?(specimen[:strata])

        { x: marker.x.to_f, y: marker.y.to_f, strata: specimen[:strata],
          spread_m: specimen[:spread_m], maturity_years: specimen[:maturity_years] }
      end
    end
  end

  def global_cover_at(year)
    couverts = @patch_recordings.filter_map do |recording|
      area = recording.recordable.area_m2
      next if area.nil?
      mine = specimens.select { |s| s[:patch_id] == recording.id }
      { area_m2: area, cover: GrowthModel.patch_cover(year: year, specimens: mine) }
    end
    GrowthModel.cover_percent(GrowthModel.global_cover(couverts))
  end

  # Remplissage par strate : le couvert qu'apporte CETTE strate seule, pondéré
  # par les surfaces — la barre dit « où en est cet étage », pas « quelle part
  # du jardin il occupe ».
  def strata_fill_series
    PaletteItem::STRATA.index_with do |strata|
      frames.map { |year| cover_of(strata_filter: [ strata ], year: year) }
    end
  end

  def shading_at(year) = cover_of(strata_filter: SHADING_STRATA, year: year)

  def cover_of(strata_filter:, year:)
    couverts = @patch_recordings.filter_map do |recording|
      area = recording.recordable.area_m2
      next if area.nil?
      mine = specimens.select { |s| s[:patch_id] == recording.id && strata_filter.include?(s[:strata]) }
      { area_m2: area, cover: GrowthModel.patch_cover(year: year, specimens: mine) }
    end
    GrowthModel.cover_percent(GrowthModel.global_cover(couverts))
  end

  # Une espèce entre en production une fois — même si elle est plantée dans
  # trois patches. La frise liste des ESPÈCES, pas des lignes de composition.
  def production_species
    @production_species ||= specimens.group_by { |s| s[:name] }
                                     .map { |name, group| { name: name, year: group.map { |s| s[:production_year] }.min } }
                                     .sort_by { |s| [ s[:year], s[:name] ] }
  end

  def milestones
    production_species.group_by { |s| s[:year] }
                      .sort_by(&:first)
                      .map { |year, group| { year: year, species: group.map { |s| s[:name] } } }
  end
end
