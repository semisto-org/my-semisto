class SessionsController < ApplicationController
  include MySemistoSessionCookies
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_path, alert: t("flash.sessions.retry_later") }

  def new
  end

  def create
    # 2026-10-21 — l'adresse principale OU une secondaire confirmée.
    if user = User.authenticate_by_any_email(params[:email_address].to_s, params[:password].to_s)
      start_new_session_for user
      redirect_to after_authentication_url
    else
      redirect_to new_session_path, alert: t("flash.sessions.bad_credentials")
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
