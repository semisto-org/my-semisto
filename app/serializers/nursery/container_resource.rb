module Nursery
  # Sérialisation API d'un contenant de production (référentiel, lecture seule).
  class ContainerResource
    include Alba::Resource

    root_key :container, :containers

    attributes :id, :name, :short_name, :volume_liters, :sort_order

    attribute :display_name do |container|
      container.display_name
    end
  end
end
