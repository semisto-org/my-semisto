# ISC-1161 (#1184) — « RÉSOLU POUR TOI ? »
#
# Pas de `require_builder_grant!` ici, et c'est le point : ce geste est celui de
# L'AUTEUR, qui n'est presque jamais bâtisseur. La garde est au modèle
# (`confirm_resolution!` / `reject_resolution!` lèvent `NotTheAuthor`), donc un
# POST forgé par quelqu'un d'autre bute au même endroit qu'un clic.
class Builder::ResolutionsController < Builder::BaseController
  def create
    @request = visible_recording!("BuilderRequest", params[:request_id])
    demande = @request.recordable

    if params[:resolved].to_s.in?(%w[1 true on])
      demande.confirm_resolution!(by: Current.user)
      redirect_to builder_request_path(@request), notice: t("builder.resolution.confirmed")
    else
      demande.reject_resolution!(by: Current.user, comment: params[:comment].presence)
      redirect_to builder_request_path(@request), notice: t("builder.resolution.rejected")
    end
  rescue BuilderRequest::NotTheAuthor
    redirect_to builder_request_path(@request), alert: t("builder.resolution.not_the_author")
  rescue BuilderRequest::TransitionNotAllowed
    # La demande n'est plus livrée — quelqu'un l'a fait bouger pendant qu'on
    # lisait. Le message dit l'état courant plutôt qu'un « erreur » opaque.
    redirect_to builder_request_path(@request),
                alert: t("builder.status.not_allowed",
                         status: t("builder.statuses.#{@request.recordable.status}"))
  end
end
