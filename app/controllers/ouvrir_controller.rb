# v2, la porte d'un lien de l'app web vers un écran v1.
#
# La couche perso de la v2 n'a pas de hub courant (décision 2026-11-30) : une
# tâche de Catalunya s'affiche à côté d'une tâche de Wallonie. Les écrans v1,
# eux, lisent le hub de la session. Un lien direct vers la tâche catalane,
# ouvert depuis une session wallonne, tomberait donc sur un 404.
#
# Cette porte trouve le hub de l'objet, vérifie que la personne a le droit de
# le voir LÀ (`Recording.visible_to`, la même règle que l'API), pose ce hub
# dans la session et redirige vers l'écran v1. Un objet invisible répond 404,
# comme un objet qui n'existe pas : la porte ne dit rien de ce qu'on ne voit pas.
class OuvrirController < ApplicationController
  skip_before_action :require_hub, raise: false

  def show
    case params[:type]
    when "recording" then ouvrir_recording
    when "projet" then ouvrir_projet
    else head :not_found
    end
  end

  private

  def ouvrir_recording
    recording = Recording.find_by(id: params[:id])
    hub = recording && hub_membre(recording.bucket&.hub_id)
    return head :not_found unless hub && Recording.visible_to(Current.user, hub).active.exists?(recording.id)

    session[:hub_id] = hub.id
    redirect_to destination(recording)
  end

  def ouvrir_projet
    projet = Project.find_by(id: params[:id])
    hub = projet && hub_membre(projet.hub_id)
    return head :not_found unless hub && Project.accessible_to(Current.user, hub).exists?(projet.id)

    session[:hub_id] = hub.id
    redirect_to project_path(projet)
  end

  def hub_membre(hub_id) = Current.user.memberships.find_by(hub_id: hub_id)&.hub

  # Une tâche ouvre sa liste, la ligne en édition, comme « Mes tâches » v1 ;
  # le reste, sa page ou à défaut son projet, comme la page « Tout ».
  def destination(recording)
    if recording.recordable_type.in?(%w[Todo Card])
      helpers.my_task_open_path(recording)
    else
      helpers.everything_item_path(recording)
    end
  end
end
