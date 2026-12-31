# Administratio — décision sur les demandes « devenir effectif » (Epic #355, P6).
# L'AG accepte les nouveaux effectifs : accepter passe l'adhésion en effectif à la
# date effective saisie (par défaut la date de l'AG), journalisé via change_type!.
class Administratio::FullMemberRequestsController < Administratio::BaseController
  # A17 (sécurité) : décider pour l'AG est réservé aux admins du hub (comme l'API).
  before_action -> { redirect_to administratio_members_path, alert: t("flash.tenancy.admins_only") unless current_membership&.admin? }
  before_action :set_request

  def accept
    effective_on = params[:effective_on].presence || Date.current.iso8601
    @request.accept!(effective_on: Date.iso8601(effective_on.to_s))
    redirect_to administratio_members_path, notice: t("flash.administratio_effectif_requests.accepted")
  rescue Date::Error
    redirect_to administratio_members_path, alert: t("errors.messages.invalid")
  end

  def decline
    @request.decline!
    redirect_to administratio_members_path, notice: t("flash.administratio_effectif_requests.declined")
  end

  private

  def set_request
    @request = current_hub.full_member_requests.pending.find(params[:id])
  end
end
