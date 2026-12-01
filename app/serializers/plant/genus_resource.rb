module Plant
  # Phase 7 — sérialisation API (lecture) d'un genre du catalogue Planto.
  class GenusResource
    include Alba::Resource

    root_key :genus, :genera

    attributes :id, :latin_name, :common_name, :description, :wikipedia_url, :audited_at

    attribute :species_ids do |genus|
      genus.species.map(&:id)
    end
  end
end
