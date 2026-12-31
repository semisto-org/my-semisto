# ISC-1554→1563 — SE CONNECTER SANS MOT DE PASSE.
#
# Pour qui perd son mot de passe, la porte la plus simple est celle qui n'en
# demande pas : on donne son adresse, on reçoit un email qui porte un LIEN et un
# CODE à 6 chiffres. Toute la mécanique (usage unique, expiration, essais bornés)
# vit dans LoginCode ; ce contrôleur ne fait que la brancher sur des écrans.
#
# Parcours :
#   new → create           demande ; même réponse que le compte existe ou non
#   code → verify          saisie du code — la voie de la PWA sur iPhone/iPad,
#                          où un lien d'email s'ouvre dans Safari et non dans l'app
#   show → redeem          le lien de l'email : le GET MONTRE un bouton, seul le
#                          POST connecte (les scanners de messagerie suivent les
#                          GET — cf. PasswordsController#resend)
#
# Cette porte n'est pas plus large que celle du mot de passe : elle s'ouvre aux
# mêmes comptes (tout humain), et se ferme aux IA (ISC-1561).
class LoginCodesController < ApplicationController
  include MySemistoSessionCookies
  allow_unauthenticated_access
  # 2026-12-16 : la coquille des écrans du compte, sans le cadre de l'app
  # (qui ajoutait une marge et faisait déborder l'illustration).
  layout "account"

  # Même garde par IP que `SessionsController#create`. Le plafond PAR COMPTE
  # (LoginCode::MAX_PER_HOUR) et les essais PAR CODE (LoginCode::MAX_ATTEMPTS)
  # vivent en base : ils tiennent entre processus et se prouvent en test, là où
  # le cache est un null_store.
  #
  # `name:` DISTINCT pour chaque déclaration : sans lui, actionpack 8.1 donne la
  # même clé (`rate-limit:login_codes:<ip>`) aux deux, et dix demandes de lien
  # épuiseraient aussi la saisie du code (relecture de sécurité, PR #1407).
  rate_limit to: 10, within: 3.minutes, only: :create, store: LoginCode::Throttle, name: "demande",
             with: -> { redirect_to new_login_code_path, alert: t("flash.login_codes.retry_later") }
  rate_limit to: 10, within: 3.minutes, only: %i[verify redeem], store: LoginCode::Throttle, name: "saisie",
             with: -> { redirect_to code_login_code_path, alert: t("flash.login_codes.retry_later") }

  def new
    # « Changer d'adresse » passe `email_address=` vide : un paramètre présent,
    # même vide, l'emporte sur l'adresse gardée en session.
    @email_address = params.key?(:email_address) ? params[:email_address] : session[:login_code_email]
  end

  # ISC-1555 — PAS D'ÉNUMÉRATION. La requête ne cherche PAS le compte : elle
  # enfile toujours le même job, avec l'adresse tapée, et c'est le job qui
  # décide s'il y a quelqu'un à qui écrire (compte connu, humain, sous ses
  # plafonds). Même travail, donc même temps de réponse, même redirection et
  # même écran, que le compte existe ou non (relecture de sécurité, PR #1407 :
  # un `find_by` suivi d'un enfilage conditionnel se mesurait au chronomètre).
  def create
    email = params[:email_address].to_s.strip.downcase
    return redirect_to(new_login_code_path, alert: t("flash.login_codes.missing_email")) if email.blank?

    LoginCodeDeliveryJob.perform_later(email)

    session[:login_code_email] = email
    redirect_to code_login_code_path
  end

  def code
    @email_address = session[:login_code_email]
  end

  def verify
    email = params[:email_address].presence || session[:login_code_email]
    return redirect_to(new_login_code_path, alert: t("flash.login_codes.missing_email")) if email.blank?

    if (user = LoginCode.redeem_code(email, params[:code]))
      sign_in_without_password(user)
    else
      session[:login_code_email] = email.to_s.strip.downcase
      redirect_to code_login_code_path, alert: t("flash.login_codes.invalid_code")
    end
  end

  # ISC-1557 — lecture seule. Le jeton n'est PAS consommé ici.
  def show
    @login_code = LoginCode.find_live_by_token(params[:token])
    render :dead unless @login_code
  end

  def redeem
    if (user = LoginCode.redeem_token(params[:token]))
      sign_in_without_password(user)
    else
      redirect_to new_login_code_path, alert: t("flash.login_codes.invalid_link")
    end
  end

  private
    # ISC-1562 — on revient là où on allait (`after_authentication_url` lit
    # `session[:return_to_after_authenticating]`, posé par `request_authentication`).
    # 2026-12-16 — un compte ouvre sa session de l'app ; un membre sans compte
    # ouvre celle de son espace membre (même cookie que l'ancien lien My Semisto).
    def sign_in_without_password(owner)
      session.delete(:login_code_email)
      if owner.is_a?(Member)
        sign_in_member(owner)
        session.delete(:return_to_after_authenticating)
        redirect_to member_landing_path
      else
        start_new_session_for owner
        redirect_to after_authentication_url
      end
    end
end
