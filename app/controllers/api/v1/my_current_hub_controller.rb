module Api
  module V1
    # v2 : « Changer de hub » dans l'app React (`/app/hubs`), le jumeau de
    # `HubsController#switch` de la v1. La couche perso de la v2 n'a pas de hub
    # courant, mais les écrans d'un hub (Réglages du hub, Administratif, Academy…)
    # lisent celui de la session : c'est lui que ce geste choisit.
    #
    #   PUT /my/current_hub { hub_id } → { current_hub { id, name } }
    #
    # Même règle que la v1 : seul un hub dont la personne est membre s'accepte
    # (404 `not_a_member` sinon, rien n'est posé). Un geste d'ÉCRAN (cookie de
    # session) : un jeton Bearer a son hub fixé par son jeton ou par `X-Hub-Id`
    # (403 `screen_only`).
    class MyCurrentHubController < BaseController
      before_action :require_screen!

      def update
        membership = Current.user.memberships.includes(:hub).find_by(hub_id: params.require(:hub_id))
        return render_error("not_a_member", :not_found) unless membership

        request.session[:hub_id] = membership.hub_id
        render json: { current_hub: { id: membership.hub_id, name: membership.hub.name } }
      end
    end
  end
end
