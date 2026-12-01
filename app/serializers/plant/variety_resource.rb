module Plant
  # Phase 7 — sérialisation API (lecture) d'une variété du catalogue Planto.
  class VarietyResource
    include Alba::Resource

    root_key :variety, :varieties

    attributes :id, :species_id, :latin_name, :common_names_fr, :description,
               :taste_rating, :productivity, :fruit_size, :storage_life, :maturity,
               # V1.x T5 — surcharge de croissance (`maturity` reste la chaîne
               # libre de saison de récolte : deux choses différentes).
               :maturity_years, :production_start_year,
               :disease_resistance, :fertility, :juice_quality,
               :characteristics, :labels, :additional_notes, :audited_at
  end
end
