class SessionsController < ApplicationController
  include MySemistoSessionCookies
  allow_unauthenticated_access only: %i[ new create ]
  # 2026-12-16 : la coquille des écrans du compte, sans le cadre de l'app
  # (qui ajoutait une marge et faisait déborder l'illustration).
  layout "sign_in"
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path(with: "password"), alert: t("flash.sessions.retry_later") }

  def new
  end

  def create
    # 2026-10-21 — l'adresse principale OU une secondaire confirmée.
    email, password = params[:email_address].to_s, params[:password].to_s
    if user = User.authenticate_by_any_email(email, password)
      start_new_session_for user
      redirect_to after_authentication_url
    # 2026-12-16 — une seule porte : un membre de l'ASBL sans compte de l'app
    # entre aussi ici, avec le mot de passe choisi par « Mot de passe oublié ? ».
    # Il n'est cherché que si l'adresse n'est pas celle d'un compte.
    elsif !User.find_by_any_email(email) && (member = Member.authenticate_by_any_email(email, password))
      session.delete(:return_to_after_authenticating)
      sign_in_member member
      redirect_to member_landing_path
    else
      redirect_to new_session_path(with: "password", email_address: params[:email_address].presence), alert: t("flash.sessions.bad_credentials")
    end
  end

  # Refonte, étape 2 — une seule connexion, donc une seule déconnexion : quitter
  # Terranova ferme aussi la session My Semisto de ce navigateur.
  def destroy
    terminate_session
    sign_out_member
    redirect_to new_session_path, status: :see_other
  end
end
