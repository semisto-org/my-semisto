module Plant
  # Phase 7 — sérialisation API (lecture) d'une espèce du catalogue Planto. Expose
  # la richesse de la fiche + les annexes imbriquées (noms communs, références).
  class SpeciesResource
    include Alba::Resource

    root_key :species, :species

    attributes :id, :genus_id, :latin_name, :common_names_fr, :plant_type, :description,
               :growth_habit, :strate, :successional_role, :forest_garden_zone,
               :height_min_cm, :height_max_cm, :spread_min_cm, :spread_max_cm,
               :foliage_type, :foliage_color, :life_cycle, :growth_rate, :root_system,
               # V1.x T5 (§8) — croissance dans le temps (vue temporelle).
               :maturity_years, :production_start_year,
               :lifespan_min_years, :lifespan_max_years,
               :origin, :hardiness, :native_countries, :is_native_belgium, :is_invasive, :is_drageonnant,
               :edible_rating, :medicinal_rating, :edible_parts, :resource_parts, :transformations,
               :exposures, :soil_types, :soil_moisture, :soil_richness, :soil_ph, :soil_texture, :watering_need,
               :fertility, :pollination_type, :pollination_distance_m, :specific_pollinators,
               :eco_services_provided, :eco_services_needed, :flower_colors,
               :flowering_months, :fruiting_months, :harvest_months, :pruning_months, :planting_seasons,
               :propagation_methods, :toxicity, :toxic_elements, :allelopathy, :additional_notes, :audited_at

    # Où l'espèce sert (palettes, projets de design, stock, spécimens). Le
    # contrôleur passe les comptes d'une page en `params[:usage]`, calculés en
    # une requête par table ; sans eux, la fiche seule les calcule.
    attribute :usage do |species|
      (params[:usage] || ::Plant::SpeciesUsage.for([ species.id ]))[species.id]
    end

    attribute :variety_ids do |species|
      species.varieties.map(&:id)
    end

    # Illustration botanique (ActiveStorage) — déposée par l'API en multipart.
    attribute :silhouette_illustration_attached do |species|
      species.silhouette_illustration.attached?
    end

    attribute :silhouette_illustration_url do |species|
      if species.silhouette_illustration.attached?
        Rails.application.routes.url_helpers.rails_blob_path(species.silhouette_illustration, only_path: true)
      end
    end
  end
end
