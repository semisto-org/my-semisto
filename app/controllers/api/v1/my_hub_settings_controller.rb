module Api
  module V1
    # v2 (C7) : les réglages simples et les intégrations du hub en React
    # (`/app/hub/settings`, `/app/hub/settings/{language,finances,taxes,welcome-screen,google-calendar,nova,api-tokens}`).
    #
    # Même garde que `/hub_settings` et que C5 : le scope `projecto` et les
    # ADMINS du hub courant (403 `forbidden` sinon). Les lectures rendent la
    # navigation des réglages et l'état de chaque écran ; les écritures passent
    # par `/hub_settings/…` (mêmes méthodes de modèle que la v1), sauf la
    # révocation d'un jeton API, qui n'avait pas d'API : `ApiToken#revoke!`,
    # cherché dans les jetons de CE hub (un jeton d'un autre hub est un 404).
    # On ne rend jamais rien du secret d'un jeton : son nom, sa personne, ses
    # scopes et ses dates.
    class MyHubSettingsController < Api::V1::HubSettings::BaseController
      # « Général » : les tuiles de la navigation, avec l'état de chacune.
      def overview
        render json: { hub_settings_overview: frame.merge(HubSettingsOverview.new(hub: current_hub).as_json) }
      end

      def simple
        render json: { hub_simple_settings: frame.merge(view.simple) }
      end

      def nova
        render json: { hub_nova_settings: frame.merge(view.nova) }
      end

      def api_tokens
        render json: { hub_api_tokens: frame.merge(view.api_tokens) }
      end

      def revoke_api_token
        token = ApiToken.where(hub: current_hub).find(params[:id])
        token.revoke! unless token.revoked_at?
        render json: { token: view.api_token(token) }
      end

      private

      def view = @view ||= HubSimpleSettings.new(hub: current_hub, welcome_address: welcome_url)

      # La navigation des réglages (C5, `HubReglagesVue#cadre`).
      def frame = HubReglagesVue.new(hub: current_hub, lecteur: Current.user).cadre
    end
  end
end
