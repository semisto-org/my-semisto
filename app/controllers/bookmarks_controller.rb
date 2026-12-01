class BookmarksController < ApplicationController
  before_action :require_hub

  def create
    # #1170 (ISC-1071) — LA SEULE ÉCRITURE TOLÉRÉE sur un projet qu'on ne fait
    # que lire, et c'est une décision explicite de Michael : « aucune action qui
    # crée des données sur le projet — si ce n'est faire un bookmark, puisque ça
    # c'est OK ». D'où `openable_recordings` ici, et nulle part ailleurs dans les
    # contrôleurs de la spine qui écrivent. `Bookmark` n'inclut pas non plus
    # `ProjectWriteGuarded` : une trace personnelle posée sur soi n'est pas une
    # écriture sur le projet.
    recording = openable_recordings.find(params[:recording_id])
    recording.toggle_bookmark!(Current.user)
    redirect_back fallback_location: root_path
  end
end
