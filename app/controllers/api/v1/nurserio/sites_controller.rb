module Api
  module V1
    module Nurserio
      # Référentiel des pépinières / points de retrait du hub. Lecture seule : les sites
      # se gèrent dans Nurserio (back-office), l'API n'en a besoin que pour rattacher un lot.
      class SitesController < BaseController
        def index
          render json: ::Nursery::SiteResource.new(hub_sites.ordered).serialize
        end
      end
    end
  end
end
