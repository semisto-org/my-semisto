module MySemisto
  # ISC-210.2/.3/.4/.6/.7 — auth par lien signé (magic link, défaut legacy).
  class SessionsController < BaseController
    layout "my_semisto_auth"

    # Actions publiques (le portail authentifié commence après la vérification).
    skip_before_action :require_member!

    # ISC-210.4 — garde par IP (Rails 8). La garde par email vit dans #create.
    # Store dédié (voir AuthThrottle) car Rails.cache est un null_store en test.
    rate_limit to: 10, within: 1.hour, only: :create,
               by:    -> { request.remote_ip },
               store: MySemisto::AuthThrottle.store,
               with:  -> { render_rate_limited }

    # Écran de connexion. 2026-12-16 (Michael) — une seule porte pour tout le
    # monde, membre ou non : l'écran de connexion de l'app (mot de passe ou
    # code par email). Les liens déjà envoyés (/auth/verify) marchent toujours.
    def new
      redirect_to new_session_path(email_address: params[:email].presence)
    end

    # Demande de lien. Réponse CONSTANTE que le compte existe ou non (anti-
    # énumération, ISC-210.2). Un email inconnu — ou celui d'un User IA sans Member
    # — n'envoie rien mais rend la même réponse.
    def create
      email = params[:email].to_s.strip.downcase
      if MySemisto::AuthThrottle.email_exceeded?(email)
        journaliser_lien_retenu(email, "rate_limited") if Member.find_by_any_email(email)
        return render_rate_limited
      end

      # P.0 (opt-in) — n'envoie le lien QUE si le membre existe ET a l'accès portail
      # activé. Membre absent OU désactivé → aucun mail, MAIS réponse identique
      # (anti-énumération intacte : rien ne distingue les trois cas).
      # 2026-10-21 — l'adresse principale OU une secondaire confirmée ; le lien
      # part à l'adresse tapée.
      member = Member.find_by_any_email(email)
      if member&.portal_reachable?
        MySemistoMailer.login_link(member, to: email).deliver_later
      elsif member
        # Journal des emails (2026-10-27) : une personne CONNUE a demandé son lien
        # et rien n'est parti — c'est exactement ce qu'un admin doit pouvoir lire
        # quand elle dit « je n'ai rien reçu ». La réponse à l'écran ne change pas.
        journaliser_lien_retenu(email, "no_portal_access")
      end

      redirect_to my_semisto_path("/login"), notice: t("my_semisto.auth.link_sent")
    end

    # Vérification du jeton. Purpose accepté : login OU impersonation (ISC-210.6).
    # Jeton invalide/expiré/étranger → login + alerte, SANS poser de cookie.
    def verify
      member, purpose = MySemisto::Token.verify_returning_purpose(params[:token])
      impersonation = purpose == MySemisto::Token::IMPERSONATION_PURPOSE

      # P.0 (opt-in) — jeton login/one-click d'un membre désactivé → refus générique,
      # aucune session. L'impersonation admin passe outre (membre OFF autorisé).
      if member && (impersonation || member.portal_reachable?)
        sign_in_member(member, impersonation: impersonation)
        redirect_to my_semisto_path(safe_redirect_path(params[:redirect]))
      else
        redirect_to new_session_path, alert: t("my_semisto.auth.invalid_link")
      end
    end

    # Déconnexion : purge le cookie du portail. Refonte, étape 2 — une seule
    # connexion, donc une seule déconnexion : si ce navigateur est aussi connecté
    # à Terranova (sans prise d'identité en cours), sa session de l'app se ferme
    # avec. Sinon le portail rouvrirait aussitôt la porte par le pont.
    def destroy
      sign_out_member
      fermer_la_session_de_l_app
      redirect_to my_semisto_path("/login"), notice: t("my_semisto.auth.logged_out")
    end

    private

    def fermer_la_session_de_l_app
      return if cookies.signed[:impersonation_id].present?

      id = cookies.signed[:session_id]
      Session.find_by(id: id)&.destroy if id.present?
      cookies.delete(:session_id)
    end

    # ISC-210.7 — garde anti open-redirect : un chemin interne seulement
    # (`CheminInterne` refuse aussi « //hote » et « /\hote »). Tout le reste → "/".
    def safe_redirect_path(raw)
      CheminInterne.sur(raw) || "/"
    end

    def journaliser_lien_retenu(email, reason)
      EmailDelivery.record_skipped!(kind: "MySemistoMailer#login_link", recipient: email, reason: reason)
    end

    # 429 sur dépassement d'un des deux seuils — SANS envoi de mail.
    def render_rate_limited
      flash.now[:alert] = t("my_semisto.auth.too_many")
      render :new, status: :too_many_requests
    end
  end
end
