module Api
  module V1
    # v2 : « Me déconnecter », dans l'en-tête de « Mon profil » (v1
    # `my_semisto/profile/_entete`, DELETE /my/logout →
    # `MySemisto::SessionsController#destroy`). Le même geste : les cookies du
    # portail sont purgés et, hors prise d'identité, la session de l'app de ce
    # navigateur se ferme avec (sinon le portail rouvrirait la porte par le pont).
    # L'écran suit `redirect`, la page de connexion du portail.
    #
    #   DELETE /my/session → { redirect }
    #
    # Un geste de l'écran seulement : un jeton Bearer reçoit 403 `screen_only`.
    class MySessionController < BaseController
      include MySemistoSessionCookies

      # Ouvert à la session du portail (membre seule) : c'est sa porte de sortie
      # depuis l'app. Quitter reste permis pendant une prise d'identité du portail.
      serves_member_session!
      self.member_session_leave = true

      before_action :require_screen!

      def destroy
        sign_out_member
        unless cookies.signed[:impersonation_id].present?
          Current.session&.destroy
          cookies.delete(:session_id)
        end
        render json: { redirect: Adresse.portail_dedie?(request.host) ? "/login" : "/my/login" }
      end
    end
  end
end
