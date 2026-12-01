module Authentication
  extend ActiveSupport::Concern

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

    # Démarre une impersonation : journalise, bascule la session active vers
    # l'utilisateur cible tout en gardant identifiable la session superadmin
    # d'origine (cookie `impersonator_session_id`).
    # #892 — jamais depuis une impersonation. La garde d'interface ne suffit pas :
    # elle regarde `Current.user`, qui EST la cible pendant une session — un
    # superadmin qui impersonne un autre superadmin pourrait donc repartir de là et
    # empiler. Le journal deviendrait illisible (qui a fait quoi, sous quelle
    # identité ?) et la sortie ne saurait plus à quelle session revenir.
    #
    # Posée ICI et non dans le contrôleur : c'est le seul passage obligé.
    ImpersonationEmpilee = Class.new(StandardError)

    def start_impersonation!(target, hub)
      raise ImpersonationEmpilee if Current.impersonation

      imp = ImpersonationSession.create!(
        superadmin: Current.user, target_user: target, hub: hub, started_at: Time.current
      )
      # ISC-1364 — on repart toujours du bandeau DÉPLIÉ (au cas où une clé
      # traînerait dans la session du superadmin).
      session.delete(:impersonation_banner_collapsed)
      cookies.signed.permanent[:impersonator_session_id] = cookie_options(Current.session.id)
      cookies.signed.permanent[:impersonation_id] = cookie_options(imp.id)

      target_session = target.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip)
      cookies.signed.permanent[:session_id] = cookie_options(target_session.id)

      Current.session = target_session
      Current.impersonation = imp
      session[:hub_id] = hub.id # l'impersoné démarre dans le hub concerné
      imp
    end

    # Sortie explicite : pose `ended_at`, détruit la session impersonée et
    # restaure la session superadmin d'origine. Robuste : si cette dernière a
    # disparu, on déconnecte proprement plutôt que de rester coincé.
    def stop_impersonation!
      imp = Current.impersonation
      return false unless imp

      imp.stop!
      Current.session&.destroy # détruit la session impersonée

      # ISC-1364 — l'état du bandeau meurt avec la prise d'identité.
      session.delete(:impersonation_banner_collapsed)
      restore_id = cookies.signed[:impersonator_session_id]
      original = Session.find_by(id: restore_id) if restore_id
      clear_impersonation_cookies
      Current.impersonation = nil

      if original
        cookies.signed.permanent[:session_id] = cookie_options(original.id)
        Current.session = original
        session[:hub_id] = nil # on repart de la sélection de hub du superadmin
        true
      else
        cookies.delete(:session_id)
        Current.session = nil
        false
      end
    end

    def clear_impersonation_cookies
      cookies.delete(:impersonation_id)
      cookies.delete(:impersonator_session_id)
    end

    def cookie_options(value)
      { value: value, httponly: true, same_site: :lax }
    end
end
