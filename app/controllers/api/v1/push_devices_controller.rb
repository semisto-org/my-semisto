module Api
  module V1
    # « Mon compte › Notifications › Sur cet appareil » (v2) : l'abonnement Web
    # Push de CE navigateur, d'après `push_controller.js` et
    # `PushSubscriptionsController` de la v1 (qui n'avait que le dépôt).
    #
    #   GET    /account/push                        → l'état côté serveur
    #   POST   /account/push_subscriptions          → dépose (idempotent) l'abonnement du navigateur
    #   DELETE /account/push_subscriptions          → retire celui de ce navigateur ({endpoint})
    #   POST   /account/push_subscriptions/test     → envoie une notification d'essai à MES appareils
    #
    # Deux gardes, comme les portes du compte : l'écran seulement (un abonnement
    # est l'adresse d'un navigateur, un jeton Bearer n'en a pas), et jamais sous
    # impersonation pour écrire (le navigateur d'un superadmin ne doit pas
    # devenir un appareil de la personne qu'il regarde).
    class PushDevicesController < BaseController
      before_action { require_scope!(:projecto) }
      before_action :require_screen!
      before_action :refuse_impersonation!, except: :show

      def show
        render json: { push: state }
      end

      # Un navigateur renouvelle parfois son abonnement : on le renvoie à chaque
      # montage de l'écran, donc la création est idempotente (même endpoint, mêmes clés).
      def create
        sub = params.require(:subscription)
        endpoint = sub[:endpoint].to_s
        return render_error("invalid", :unprocessable_content, messages: [ "Adresse d'abonnement manquante." ]) if endpoint.blank?

        # L'adresse d'un navigateur est unique : si elle est déjà celle de quelqu'un
        # d'autre (compte partagé sur un poste, déconnexion sans retrait), elle passe
        # à la personne connectée plutôt que d'échouer en 500.
        record = PushSubscription.find_or_initialize_by(endpoint: endpoint)
        record.user = Current.user
        record.p256dh_key = sub.dig(:keys, :p256dh)
        record.auth_key = sub.dig(:keys, :auth)
        record.save!
        render json: { push: state }, status: :created
      end

      def destroy
        endpoint = params.require(:endpoint).to_s
        Current.user.push_subscriptions.where(endpoint: endpoint).destroy_all
        render json: { push: state }
      end

      def test
        return render_error("not_configured", :unprocessable_content) unless WebPushService.configured?
        return render_error("no_device", :unprocessable_content) unless Current.user.push_subscriptions.exists?

        WebPushService.deliver(user: Current.user, title: I18n.t("account.notifications.device.test_title"),
                               body: I18n.t("account.notifications.device.test_body"), path: "/app/account/notifications")
        render json: { push: state.merge(sent: true) }
      end

      private

      def state
        { configured: WebPushService.configured?,
          vapid_public_key: ENV["VAPID_PUBLIC_KEY"].presence,
          devices: Current.user.push_subscriptions.count,
          web_push_enabled: Current.user.web_push_enabled }
      end

      def refuse_impersonation!
        return if performed? || Current.impersonation.nil?

        render_error("impersonation_refused", :forbidden, messages: [ I18n.t("account.security.impersonation_refused") ])
      end
    end
  end
end
