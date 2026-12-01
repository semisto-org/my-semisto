# Phase 7 (ISA couche J) — le catalogue botanique GLOBAL de Planto, repris de
# l'ancienne app (`~/code/terranova`, tables `plant_*`). Données PARTAGÉES
# cross-hub : AUCUNE colonne `hub_id` (scope_regime :global). Genus → Species →
# Variety + annexes polymorphes (noms communs, références, photos, notes,
# contributeurs). La richesse des fiches est reprise du legacy ; la partie
# « palette / constructeur » ne l'est PAS.
#
# Réversibilité : `down` supprime les tables du catalogue (schéma). Il n'annule
# pas un éventuel import (les données viennent de l'ancienne app, ré-importables).
class CreatePlantoCatalog < ActiveRecord::Migration[8.1]
  def change
    # ── Genre ────────────────────────────────────────────────────────────────
    create_table :plant_genera do |t|
      t.string  :latin_name, null: false
      t.string  :common_name, default: "", null: false
      t.text    :description, default: "", null: false
      t.string  :wikipedia_url, default: "", null: false
      t.datetime :audited_at
      t.timestamps
    end
    add_index :plant_genera, :latin_name, unique: true

    # ── Espèce ───────────────────────────────────────────────────────────────
    create_table :plant_species do |t|
      t.references :genus, foreign_key: { to_table: :plant_genera }, index: true
      t.string  :latin_name, null: false
      t.string  :common_names_fr, default: "", null: false
      t.string  :plant_type, null: false, default: "shrub"
      t.text    :description, default: "", null: false

      # Port / morphologie
      t.string  :growth_habit
      t.string  :strate
      t.string  :successional_role
      t.string  :forest_garden_zone, default: "edge", null: false
      t.integer :height_min_cm
      t.integer :height_max_cm
      t.string  :height_description, default: "", null: false
      t.integer :spread_min_cm
      t.integer :spread_max_cm
      t.string  :spread_description, default: "", null: false
      t.string  :foliage_type, default: "deciduous", null: false
      t.string  :foliage_color, default: "green", null: false
      t.string  :life_cycle, default: "perennial", null: false
      t.string  :growth_rate, default: "medium", null: false
      t.string  :root_system, default: "fibrous", null: false
      t.integer :lifespan_min_years
      t.integer :lifespan_max_years

      # Origine / statut
      t.string  :origin, default: "", null: false
      t.string  :hardiness, default: "", null: false
      t.jsonb   :native_countries, default: [], null: false
      t.boolean :is_native_belgium, default: false, null: false
      t.boolean :is_invasive, default: false, null: false
      t.boolean :is_drageonnant, default: false, null: false

      # Ressources (comestibilité, usages)
      t.integer :edible_rating
      t.integer :medicinal_rating
      t.jsonb   :edible_parts, default: [], null: false
      t.jsonb   :resource_parts, default: {}, null: false
      t.jsonb   :transformations, default: [], null: false
      t.text    :therapeutic_properties

      # Conditions de culture
      t.jsonb   :exposures, default: [], null: false
      t.jsonb   :soil_types, default: [], null: false
      t.string  :soil_moisture, default: "moist", null: false
      t.string  :soil_richness, default: "moderate", null: false
      t.jsonb   :soil_ph, default: [], null: false
      t.jsonb   :soil_texture, default: [], null: false
      t.string  :watering_need, default: "3", null: false

      # Pollinisation / fertilité
      t.string  :fertility, default: "self-fertile", null: false
      t.string  :pollination_type, default: "insect", null: false
      t.integer :pollination_distance_m
      t.jsonb   :specific_pollinators, default: [], null: false

      # Écosystème
      t.jsonb   :eco_services_provided, default: [], null: false
      t.jsonb   :eco_services_needed, default: [], null: false
      t.jsonb   :flower_colors, default: [], null: false

      # Calendrier
      t.jsonb   :flowering_months, default: [], null: false
      t.jsonb   :fruiting_months, default: [], null: false
      t.jsonb   :harvest_months, default: [], null: false
      t.jsonb   :pruning_months, default: [], null: false
      t.jsonb   :planting_seasons, default: [], null: false
      t.jsonb   :propagation_methods, default: [], null: false

      # Précautions
      t.jsonb   :toxicity, default: {}, null: false
      t.text    :toxic_elements
      t.string  :allelopathy

      t.text    :additional_notes
      t.datetime :audited_at
      t.timestamps
    end
    add_index :plant_species, :latin_name, unique: true
    add_index :plant_species, :strate
    add_index :plant_species, :plant_type

    # ── Variété ──────────────────────────────────────────────────────────────
    create_table :plant_varieties do |t|
      t.references :species, foreign_key: { to_table: :plant_species }, index: true
      t.string  :latin_name, null: false
      t.string  :common_names_fr, default: "", null: false
      t.text    :description, default: "", null: false
      t.integer :taste_rating
      t.string  :productivity, default: "", null: false
      t.string  :fruit_size, default: "", null: false
      t.string  :storage_life, default: "", null: false
      t.string  :maturity, default: "", null: false
      t.string  :disease_resistance, default: "", null: false
      t.string  :fertility, default: "", null: false
      t.string  :juice_quality, default: "", null: false
      t.jsonb   :characteristics, default: [], null: false
      t.jsonb   :labels, default: [], null: false
      t.text    :additional_notes, default: "", null: false
      t.datetime :audited_at
      t.timestamps
    end

    # ── Contributeur (attribution des photos / notes) ────────────────────────
    create_table :plant_contributors do |t|
      t.string   :name, null: false
      t.string   :avatar_url, default: "", null: false
      t.string   :lab_id
      t.datetime :joined_at, null: false
      t.timestamps
    end

    # ── Annexes polymorphes (target = genus | species | variety) ─────────────
    create_table :plant_common_names do |t|
      t.string  :target_type, null: false
      t.bigint  :target_id, null: false
      t.string  :language, default: "fr", null: false
      t.string  :name, null: false
      t.timestamps
    end
    add_index :plant_common_names, %i[target_type target_id]

    create_table :plant_references do |t|
      t.string  :target_type, null: false
      t.bigint  :target_id, null: false
      t.string  :reference_type, null: false
      t.string  :title, null: false
      t.string  :url, null: false
      t.string  :source, default: "", null: false
      t.timestamps
    end
    add_index :plant_references, %i[target_type target_id]

    create_table :plant_photos do |t|
      t.string  :target_type, null: false
      t.bigint  :target_id, null: false
      t.references :contributor, foreign_key: { to_table: :plant_contributors }, index: true
      t.string  :url, default: "", null: false
      t.string  :caption, default: "", null: false
      t.string  :role
      t.string  :license
      t.string  :attribution_author
      t.string  :source_platform
      t.timestamps
    end
    add_index :plant_photos, %i[target_type target_id]

    create_table :plant_notes do |t|
      t.string  :target_type, null: false
      t.bigint  :target_id, null: false
      t.references :contributor, foreign_key: { to_table: :plant_contributors }, index: true
      t.text    :content, null: false
      t.string  :language, default: "fr", null: false
      t.timestamps
    end
    add_index :plant_notes, %i[target_type target_id]
  end
end
