# ISC-1156/1158 (#1184) — FAIRE AVANCER UNE DEMANDE.
#
# Ce contrôleur ne DÉCIDE rien : le graphe, la garde du grant, la raison
# obligatoire, l'événement, le commentaire et les notifications vivent dans
# `BuilderRequest#transition!`. Ici on traduit un clic en appel, et un refus du
# modèle en phrase française. C'est la règle spine #876 : une garde qui ne
# tiendrait que côté web serait une garde contournable par un jeton — et
# `PATCH /api/v1/builder/requests/:id/status` emprunte exactement la même porte.
#
# `new` rend la MODALE d'une transition donnée (`?to=planned`) dans un Turbo
# Frame, à la demande : une modale par transition rendue d'avance sur chaque
# fiche, ce serait six formulaires dans le DOM de toutes les pages.
class Builder::StatusesController < Builder::BaseController
  before_action :require_builder_grant!

  def new
    @request = demande!(params[:request_id])
    @to = transition_demandee(@request)
    # Un `?to=` qui ne mène nulle part n'ouvre pas une modale vide : on renvoie
    # sur la fiche avec le refus écrit. C'est un paramètre d'URL, donc n'importe
    # qui peut l'écrire.
    return refuser(@request) if @to.nil?

    render layout: false
  end

  def create
    @request = demande!(params[:request_id])
    cible = params[:to].to_s
    @request.recordable.transition!(to: cible, by: Current.user,
                                    note: params[:note].presence, reason: params[:reason].presence)
    redirect_to builder_request_path(@request),
                notice: t("builder.status.done", status: t("builder.statuses.#{cible}"))
  rescue BuilderRequest::TransitionNotAllowed
    refuser(@request)
  rescue BuilderRequest::ReasonRequired
    redirect_to builder_request_path(@request), alert: t("builder.status.reason_required")
  rescue BuilderRequest::NotABuilder
    redirect_to builder_request_path(@request), alert: t("builder.status.not_a_builder")
  end

  private

  def demande!(id) = visible_recording!("BuilderRequest", id)

  # La transition demandée, VÉRIFIÉE contre le graphe avant même d'ouvrir la
  # modale : le menu n'en propose pas d'autres, mais l'URL est publique.
  def transition_demandee(recording)
    voulue = params[:to].to_s
    recording.recordable.allowed_transitions(Current.user).include?(voulue) ? voulue : nil
  end

  def refuser(recording)
    redirect_to builder_request_path(recording),
                alert: t("builder.status.not_allowed",
                         status: t("builder.statuses.#{recording.recordable.status}"))
  end
end
