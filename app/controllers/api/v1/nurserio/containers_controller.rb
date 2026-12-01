module Api
  module V1
    module Nurserio
      # Référentiel des contenants de production (G9, C1.3…) du hub. Lecture seule :
      # même raison que les sites — l'API n'en a besoin que pour rattacher un lot.
      class ContainersController < BaseController
        def index
          render json: ::Nursery::ContainerResource.new(hub_containers.ordered).serialize
        end
      end
    end
  end
end
