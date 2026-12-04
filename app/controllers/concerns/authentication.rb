module Authentication
  extend ActiveSupport::Concern
  # Démarrer et quitter une prise d'identité : le même code pour l'écran v1 et
  # l'API de l'app (`ImpersonationGestures`), jamais deux écritures.
  include ImpersonationGestures
  # Le nom historique du refus d'empiler (#892), lu par `Network::ImpersonationsController`.
  ImpersonationEmpilee = ImpersonationGestures::ImpersonationEmpilee

  included do
    before_action :require_authentication
    # ISC-239/240 — après l'auth, on résout une éventuelle impersonation active
    # (superadmin ayant pris l'identité d'un admin de hub). Résolue partout, donc
    # le bandeau permanent (#131) et l'annotation d'Event s'appliquent globalement.
    before_action :resume_impersonation
    helper_method :authenticated?, :impersonating?, :current_impersonation, :impersonation_banner_collapsed?
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private
    def authenticated?
      resume_session
    end

    def require_authentication
      resume_session || request_authentication
    end

    def resume_session
      Current.session ||= find_session_by_cookie
    end

    def find_session_by_cookie
      Session.find_by(id: cookies.signed[:session_id]) if cookies.signed[:session_id]
    end

    def request_authentication
      session[:return_to_after_authenticating] = request.url
      redirect_to new_session_path
    end

    # Refonte, étape 4 — on arrive sur l'accueil choisi (membre ou travail), pas
    # sur la grille des projets.
    def after_authentication_url
      session.delete(:return_to_after_authenticating) || accueil_url
    end

    def start_new_session_for(user)
      user.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
        Current.session = session
        cookies.signed.permanent[:session_id] = { value: session.id, httponly: true, same_site: :lax }
      end
    end

    def terminate_session
      Current.session.destroy
      cookies.delete(:session_id)
    end

    # --- Impersonation (ISC-239/240, #131) -----------------------------------

    def impersonating? = Current.impersonation.present?
    def current_impersonation = Current.impersonation

    # ISC-1364 (#1321) — LE BANDEAU REPLIÉ EST UN ÉTAT DE SESSION, PAS UNE
    # PRÉFÉRENCE D'UTILISATEUR. Il meurt avec la prise d'identité (cf.
    # `stop_impersonation!`), si bien que la suivante repart DÉPLIÉE : la
    # sécurité d'ISC-239 recommence toujours au maximum.
    #
    # Côté serveur et non en JS : chaque page — servie par Turbo Drive ou non —
    # arrive DÉJÀ dans le bon état, sans flash du bandeau complet avant qu'un
    # script ne le replie. C'est aussi ce qui permet à l'éditeur de connaître la
    # hauteur du bandeau au moment où il compose sa colonne.
    def impersonation_banner_collapsed?
      impersonating? && session[:impersonation_banner_collapsed].present?
    end

    # Reconstitue Current.impersonation depuis le cookie signé. La session active
    # (cookie `session_id`) est celle de l'utilisateur impersoné ; le cookie
    # `impersonation_id` désigne la ligne de journal ouverte qui la gouverne.
    def resume_impersonation
      return unless resume_session # sans session active, pas d'impersonation

      id = cookies.signed[:impersonation_id]
      unless id
        Current.impersonation = nil
        return
      end

      imp = ImpersonationSession.open.find_by(id: id)
      if imp && imp.target_user_id == Current.session.user_id
        Current.impersonation = imp
      else
        # Cookie périmé (session close ailleurs, > 24 h nettoyée…) : on nettoie et
        # on ne reste jamais coincé dans un état d'impersonation fantôme.
        clear_impersonation_cookies
        Current.impersonation = nil
      end
    end
end
