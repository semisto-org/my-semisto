module Api
  module V1
    module Nurserio
      # Surface API dédiée de Nurserio (pépinière). Les modèles pépinière ne sont pas
      # des recordables (registre ISC-224) : namespace propre, patron `api/v1/plant/`,
      # mais HUB-SCOPÉ (garde `set_api_hub` héritée) et derrière le scope `nurserio`
      # (ISC-225). Le lot atteint son hub VIA son site (`scope_regime :hub, via: :site`).
      class BaseController < Api::V1::BaseController
        before_action -> { require_scope!(:nurserio) }

        private

        def hub_sites = ::Nursery::Site.where(hub_id: current_hub.id)
        def hub_containers = ::Nursery::Container.where(hub_id: current_hub.id)
        def hub_stock_batches = ::Nursery::StockBatch.where(site_id: hub_sites.select(:id))
      end
    end
  end
end
