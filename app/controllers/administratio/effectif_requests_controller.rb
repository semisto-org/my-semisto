# Administratio — décision sur les demandes « devenir effectif » (Epic #355, P6).
# L'AG accepte les nouveaux effectifs : accepter passe l'adhésion en effectif à la
# date effective saisie (par défaut la date de l'AG), journalisé via change_type!.
class Administratio::EffectifRequestsController < Administratio::BaseController
  before_action :set_request

  def accept
    effective_on = params[:effective_on].presence || Date.current.to_s
    @request.accept!(effective_on: Date.parse(effective_on))
    redirect_to administratio_members_path, notice: t("flash.administratio_effectif_requests.accepted")
  end

  def decline
    @request.decline!
    redirect_to administratio_members_path, notice: t("flash.administratio_effectif_requests.declined")
  end

  private

  def set_request
    @request = current_hub.effectif_requests.pending.find(params[:id])
  end
end
