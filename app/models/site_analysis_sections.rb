# 7b.4-V1.x T1 (ISC-512) — la trame de l'analyse de site, reprise CHAMP PAR CHAMP
# du legacy (`Design::SiteAnalysis::SECTION_CORE_FIELDS` + le formulaire
# `SiteAnalysisTab`). Référentiel serveur : la structure vit ici, les libellés
# dans `config/locales` (règle i18n du projet), l'état par projet dans le JSONB
# `site_analyses.sections`.
#
# Les clés de section et de champ sont des identifiants PERMANENTS : l'import
# legacy (ISC-517) et les contributions du porteur (ISC-519) écrivent dessus.
# On ajoute, on ne renomme jamais.
module SiteAnalysisSections
  module_function

  # 12 sections, dans l'ordre de lecture du terrain : le ciel, puis le sol, puis
  # le vivant, puis les humains.
  DEFINITION = [
    { key: "climate", fields: %w[temperature rain wind sun exposure_constraints] },
    { key: "microclimate", fields: %w[heat_islands wind_corridors shade frost_pockets] },
    { key: "geomorphology", fields: %w[topography slope orientation relief constraints] },
    { key: "water", fields: %w[network rainwater runoff flood_risk drainage] },
    { key: "soil", fields: %w[texture structure ph organic_matter contamination] },
    { key: "vegetation", fields: %w[existing_flora existing_fauna habitats ecological_pressures] },
    { key: "buildings", fields: %w[adjacent_buildings heritage networks constraints] },
    { key: "access", fields: %w[road_access pedestrian_access logistics parking constraints] },
    { key: "zoning", fields: %w[categories prescriptions opportunities constraints] },
    { key: "aesthetics", fields: %w[views identity materials ambience references] },
    { key: "socio_economic", fields: %w[neighbors uses nuisances opportunities regulations] },
    { key: "client_observations", fields: %w[expectations uses constraints wishlist] }
  ].freeze

  # Catégories de zonage (legacy `ZONING_CATEGORIES`) — cases à cocher, pas du texte.
  ZONING_CATEGORIES = %w[zone_agricole zone_habitat zone_forestiere zone_naturelle zone_mixte autre].freeze

  # Champs à cases à cocher : rendus autrement qu'une zone de texte.
  CHECKBOX_FIELDS = { "zoning" => { "categories" => ZONING_CATEGORIES } }.freeze

  # Les 2 tooltips pédagogiques du legacy — le savoir de la méthode, pas de la
  # décoration : ils disent OÙ chercher la donnée. Conservés à l'identique.
  TOOLTIP_FIELDS = [ %w[climate temperature], %w[climate rain] ].freeze

  def keys = DEFINITION.map { |s| s[:key] }

  def fields_for(section_key)
    entry = DEFINITION.find { |s| s[:key] == section_key.to_s }
    entry ? entry[:fields] : []
  end

  def valid_section?(key) = keys.include?(key.to_s)

  def checkbox_options(section_key, field_key)
    CHECKBOX_FIELDS.dig(section_key.to_s, field_key.to_s)
  end

  def tooltip?(section_key, field_key)
    TOOLTIP_FIELDS.include?([ section_key.to_s, field_key.to_s ])
  end

  # Un champ est « rempli » quand il porte du texte (ou au moins une case cochée).
  def filled?(value)
    case value
    when nil then false
    when Array then value.any? { |v| v.to_s.strip.present? }
    else value.to_s.strip.present?
    end
  end

  # Avancement d'une section : combien de ses champs portent quelque chose.
  def filled_count(section_key, data)
    fields_for(section_key).count { |f| filled?(data.is_a?(Hash) ? data[f] : nil) }
  end

  def total_fields = DEFINITION.sum { |s| s[:fields].size }
end
