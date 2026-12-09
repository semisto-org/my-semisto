module Api
  module V1
    # v2 : « Pour toi », les notifications tous hubs (`NotificationsPersonnelles`).
    #   GET  /my/notifications       : « À toi de jouer » et « Du nouveau » ;
    #   GET  /my/notifications/history : l'HISTORIQUE du hub courant (v1
    #                                  `notifications#index`) : nouveautes et precedentes ;
    #   POST /my/notifications/read  : `ids` (une ligne : « Fait », ou ouverte),
    #                                  sinon tout « Du nouveau » (« Tout vu »).
    # On ne lit ni ne marque jamais que SES notifications, de SES hubs.
    class MyNotificationsController < BaseController
      IDS_MAX = 500 # autant que ce que l'écran peut montrer
      def index
        render json: { my_notifications: NotificationsPersonnelles.new(Current.user).as_json }
      end

      def history
        render json: { notifications_history: NotificationsPersonnelles.new(Current.user).historique(Current.hub) }
      end

      def read
        # `ids` présent mais vide ne veut jamais dire « tout » : seul son ABSENCE le dit.
        ids = (params[:ids] || []) if params.key?(:ids)
        if ids && (!ids.is_a?(Array) || ids.size > IDS_MAX || !ids.all? { _1.is_a?(Integer) || _1.is_a?(String) })
          return render_error("invalid_ids", :unprocessable_entity)
        end

        marque = NotificationsPersonnelles.new(Current.user).marquer_lues!(ids: ids)
        render json: { marked_read: marque }
      end
    end
  end
end
