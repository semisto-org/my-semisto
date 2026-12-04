module Api
  module V1
    # v2 : « Mes brouillons », tous hubs fusionnés (`MesBrouillons`). Les gestes
    # restent ceux de l'API des brouillons, avec le hub de la ligne en X-Hub-Id :
    # DELETE /drafts/{id}, POST /drafts/{id}/unschedule ; reprendre la rédaction
    # passe par l'adresse de la ligne (`url`).
    class MyDraftsController < BaseController
      def index
        render json: { my_drafts: MesBrouillons.new(Current.user).as_json }
      end
    end
  end
end
