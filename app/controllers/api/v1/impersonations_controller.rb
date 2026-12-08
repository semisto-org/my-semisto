module Api
  module V1
    # v2 : le bandeau de prise d'identité de l'app React (v1
    # `shared/_impersonation_banner`, `ImpersonationsController` racine).
    #
    #   DELETE /impersonation         → quitte : { redirect, message }
    #   PATCH  /impersonation/banner  → replie / déplie le bandeau : { collapsed }
    #
    # Comme en v1, ces gestes sont HORS garde superadmin : pendant la prise
    # d'identité, `Current.user` est la personne impersonée, et elle doit pouvoir
    # sortir depuis n'importe quel écran. Sans hub non plus (`set_api_hub`
    # sauté) : rien ne doit pouvoir coincer la sortie. Gestes de l'écran
    # seulement (403 `screen_only` pour un jeton Bearer) : ils basculent les
    # cookies de CE navigateur, par le même code serveur que la v1
    # (`ImpersonationGestures#stop_impersonation!`).
    class ImpersonationsController < BaseController
      include ImpersonationGestures

      skip_before_action :set_api_hub
      before_action :require_screen!
      before_action :require_impersonation!

      def destroy
        name = Current.impersonation.target_user.display_name
        redirect, message =
          if stop_impersonation!
            [ "/app/network/impersonations", I18n.t("network.impersonation.ended", name: name) ]
          else
            # Session superadmin d'origine introuvable : nettoyé et déconnecté.
            [ "/session/new", I18n.t("network.impersonation.ended_logged_out") ]
          end
        # Le message de la v1 suit l'écran rechargé : flash pour une page v1,
        # repris par `SpaController` pour une page de l'app.
        request.flash[:notice] = message
        render json: { redirect: redirect, message: message }
      end

      # ISC-1364 (#1321) : le même état de session que la v1 : la page suivante,
      # v1 ou app, arrive déjà repliée ou dépliée.
      def banner
        session[:impersonation_banner_collapsed] = !session[:impersonation_banner_collapsed].present?
        session.delete(:impersonation_banner_collapsed) unless session[:impersonation_banner_collapsed]
        render json: { collapsed: session[:impersonation_banner_collapsed].present? }
      end

      private

      def require_impersonation!
        return if performed?
        render_error("not_impersonating", :conflict) unless Current.impersonation
      end
    end
  end
end
