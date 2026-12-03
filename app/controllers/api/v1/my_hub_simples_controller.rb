module Api
  module V1
    # v2 (C7) : les réglages simples et les intégrations du hub en React
    # (`/app/hub/reglages/{langue,finances,fiscalite,accueil,google,nova,jetons}`).
    #
    # Même garde que `/hub_settings` et que C5 : le scope `projecto` et les
    # ADMINS du hub courant (403 `forbidden` sinon). Les lectures rendent la
    # navigation des réglages et l'état de chaque écran ; les écritures passent
    # par `/hub_settings/…` (mêmes méthodes de modèle que la v1), sauf la
    # révocation d'un jeton API, qui n'avait pas d'API : `ApiToken#revoke!`,
    # cherché dans les jetons de CE hub (un jeton d'un autre hub est un 404).
    # On ne rend jamais rien du secret d'un jeton : son nom, sa personne, ses
    # scopes et ses dates.
    class MyHubSimplesController < Api::V1::HubSettings::BaseController
      def simples
        render json: { hub_reglages_simples: cadre.merge(vue.simples) }
      end

      def nova
        render json: { hub_reglages_nova: cadre.merge(vue.nova) }
      end

      def jetons
        render json: { hub_reglages_jetons: cadre.merge(vue.jetons) }
      end

      def revoquer_jeton
        jeton = ApiToken.where(hub: current_hub).find(params[:id])
        jeton.revoke! unless jeton.revoked_at?
        render json: { jeton: vue.jeton(jeton) }
      end

      private

      def vue = @vue ||= HubReglagesSimples.new(hub: current_hub, adresse_accueil: welcome_url)

      def cadre = HubReglagesVue.new(hub: current_hub, lecteur: Current.user).cadre
    end
  end
end
