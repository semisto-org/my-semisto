module Api
  module V1
    module Network
      # ISC-237/238 — base de l'API réseau (couche N, 2ᵉ exception gouvernée à
      # l'isolation). Superadmin UNIQUEMENT + scope `network` requis. Contrairement à
      # l'API historique, elle est CROSS-HUB : on saute l'isolation par hub
      # (`set_api_hub`) puisque le réseau agit au-dessus des hubs. Elle n'expose que
      # des agrégats (ISC-241) — jamais le contenu d'un hub.
      class BaseController < Api::V1::BaseController
        skip_before_action :set_api_hub
        before_action -> { require_scope!(:network) }
        before_action :require_superadmin!

        private

        def require_superadmin!
          return if performed?
          render_error("forbidden", :forbidden) unless Current.user&.superadmin?
        end
      end
    end
  end
end
