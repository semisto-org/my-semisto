# ISC-1152 (#1183) — LES NOTES INTERNES, UN CHAMP ET RIEN D'AUTRE.
#
# Pas de fil parallèle, pas de sous-système de visibilité sur les commentaires
# (principe du projet) : la seule zone réservée aux bâtisseurs du Builder est
# `builder_notes`, un rich text sur la demande. Ce contrôleur n'a donc qu'une
# action, et elle écrit un champ.
#
# Le grant est exigé DEUX FOIS, et ce n'est pas une redondance : ici pour que le
# refus soit un 403 propre, et dans le serializer pour que l'API ne puisse pas
# rendre le champ à un jeton sans grant même si une route neuve l'oubliait.
class Builder::NotesController < Builder::BaseController
  before_action :require_builder_grant!

  def update
    @request = visible_recording!("BuilderRequest", params[:request_id])
    @request.recordable.update!(builder_notes: params.dig(:builder_request, :builder_notes).to_s)
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to builder_request_path(@request) }
    end
  end
end
