# ISC-1151 (#1183) — FUSIONNER DEUX DEMANDES.
#
# `new` rend la MODALE (champ de recherche alimenté par l'endpoint `similar` de
# B2, ou lien collé à la main) ; `create` exécute. Le geste lui-même vit au
# modèle (`BuilderRequest#merge_into!`) : les quatre refus, l'union des voix et
# des abonnements, les deux commentaires, les événements et la notification y
# sont écrits une fois, et l'API emprunte exactement la même porte.
#
# IRRÉVERSIBLE EN V1 — c'est dit dans la modale, avant le clic, et pas après.
class Builder::MergesController < Builder::BaseController
  before_action :require_builder_grant!

  def new
    @request = demande!(params[:request_id])
    render layout: false
  end

  def create
    @request = demande!(params[:request_id])
    maitresse = maitresse_demandee
    return refuser(t("builder.merge.not_found")) if maitresse.nil?

    @request.recordable.merge_into!(maitresse.recordable, by: Current.user)
    redirect_to builder_request_path(maitresse), notice: t("builder.merge.done", title: maitresse.title)
  rescue BuilderRequest::CannotMerge => e
    refuser(t("builder.merge.refused.#{e.message}", default: t("builder.merge.refused.generic")))
  end

  private

  def demande!(id) = visible_recording!("BuilderRequest", id)

  # DEUX chemins vers la même cible, parce que les gens s'y prennent de deux
  # façons : la recherche de la modale pose un `into` (l'id du recording), et
  # celui qui a l'autre demande ouverte dans un onglet colle son LIEN. On accepte
  # le lien tel quel et on en extrait l'identifiant — refuser un collage parce
  # qu'il porte « https:// » serait un refus de pure forme.
  def maitresse_demandee
    id = params[:into].presence || identifiant_dans(params[:url])
    return nil if id.blank?

    demandes_visibles.find_by(id: id)
  end

  def identifiant_dans(url) = url.to_s[%r{/builder/requests/(\d+)}, 1]

  def demandes_visibles
    visible_recordings.active.where(recordable_type: "BuilderRequest", bucket_id: builder_project.id)
  end

  def refuser(message)
    redirect_to builder_request_path(@request), alert: message
  end
end
