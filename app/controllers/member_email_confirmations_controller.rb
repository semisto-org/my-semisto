# 2026-10-21 — LE LIEN QUI REND UNE ADRESSE SECONDAIRE ACTIVE (voir `MemberEmail`).
#
# Même règle que le lien de connexion (ISC-1557) : le GET MONTRE un bouton, seul
# le POST confirme. Les scanners de messagerie suivent les GET ; s'ils
# confirmaient, l'adresse serait « prouvée » sans que personne n'ait rien lu.
#
# Sans authentification : on confirme souvent depuis le téléphone où arrive la
# Gmail, pas depuis le navigateur où l'on est connecté. Le jeton suffit — il est
# signé, lié à l'adresse et meurt à la confirmation.
class MemberEmailConfirmationsController < ApplicationController
  allow_unauthenticated_access
  rate_limit to: 20, within: 3.minutes, only: :create,
             with: -> { redirect_to root_path, alert: t("adresses_secondaires.flash.retry_later") }

  def show
    @member_email = MemberEmail.find_by_token_for(:confirmation, params[:token].to_s)
    render :dead unless @member_email
  end

  def create
    member_email = MemberEmail.find_by_token_for(:confirmation, params[:token].to_s)
    return render(:dead, status: :unprocessable_entity) unless member_email

    member_email.confirm!
    @member_email = member_email
    render :done
  end
end
