module Nursery
  # Sérialisation API d'une pépinière / point de retrait (référentiel, lecture seule).
  class SiteResource
    include Alba::Resource

    root_key :site, :sites

    attributes :id, :name, :nursery_type, :integration, :is_pickup_point,
               :city, :postal_code, :country, :specialties
  end
end
