module Api
  module V1
    module Academio
      # Les référentiels de la lentille : types de formation et lieux. Lecture —
      # leur administration reste un geste d'écran.
      class ReferentialsController < BaseController
        def types
          types = TrainingType.where(hub: Current.hub).order(:name)
          render json: { types: types.map { |t| { id: t.id, name: t.name, color: t.color, description: t.description, experience: t.experience } } }
        end

        def locations
          locations = TrainingLocation.where(hub: Current.hub).order(:name)
          render json: { locations: locations.map { |l|
            { id: l.id, name: l.name, address: l.address, capacity: l.capacity,
              has_accommodation: l.has_accommodation, location_type: l.location_type }
          } }
        end
      end
    end
  end
end
