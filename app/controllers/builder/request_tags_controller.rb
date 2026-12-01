# ISC-1150 (#1183) — LES ÉTIQUETTES D'UNE DEMANDE.
#
# Poser et retirer une étiquette sont des gestes de BÂTISSEUR (D7) : la garde
# est au modèle (`BuilderRequest#tag!` lève `NotABuilder`), et
# `require_builder_grant!` la double ici pour que le refus soit une réponse HTTP
# propre plutôt qu'une 500 traduite.
class Builder::RequestTagsController < Builder::BaseController
  before_action :require_builder_grant!

  def create
    @request = demande!(params[:request_id])
    @request.recordable.tag!(params[:names].presence || params[:name], by: Current.user)
    rendre_les_pastilles
  end

  def destroy
    @request = demande!(params[:request_id])
    # L'identifiant de l'URL est celui du `Tag`, pas du lien : un nom dans un
    # chemin se casse au premier accent mal encodé, et deux tags ne peuvent pas
    # porter le même id.
    tag = Tag.find_by(id: params[:id])
    @request.recordable.untag!(tag.name, by: Current.user) if tag
    rendre_les_pastilles
  end

  private

  def demande!(id) = visible_recording!("BuilderRequest", id)

  def rendre_les_pastilles
    @request.reload
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to builder_request_path(@request) }
    end
  end
end
