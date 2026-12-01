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
    when "notification" then ouvrir_notification
    when "nouveau_message" then ouvrir_nouveau_message
    else head :not_found
    end
  end

  private

  def ouvrir_recording
    recording = Recording.find_by(id: params[:id])
    hub = recording && hub_qui_montre(recording)
    return head :not_found unless hub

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

  # « Nouveau message » de l'onglet Messages v2 : l'écran de rédaction v1 du
  # tableau, dans son hub. Même règle que `recording` (le tableau doit m'être
  # visible) ; l'écriture, elle, reste gardée par le modèle à la publication.
  def ouvrir_nouveau_message
    tableau = Recording.find_by(id: params[:id], recordable_type: "MessageBoard")
    hub = tableau && hub_qui_montre(tableau)
    return head :not_found unless hub

    session[:hub_id] = hub.id
    redirect_to new_message_board_message_path(tableau)
  end

  # Une mention : comme `notifications#open` en v1, la suivre la marque lue
  # (jamais sur un préchargement), puis mène à ce dont elle parle.
  def ouvrir_notification
    notification = Notification.where(recipient: Current.user).find_by(id: params[:id])
    return head :not_found unless notification && hub_membre(notification.hub_id)

    notification.mark_read! unless requete_speculative?
    recording = notification.recording
    hub = recording && hub_qui_montre(recording)
    session[:hub_id] = (hub || hub_membre(notification.hub_id)).id
    redirect_to hub ? helpers.everything_item_path(recording) : notifications_path
  end

  # Le hub d'où la personne voit ce recording : celui de son projet d'abord,
  # sinon un autre de ses hubs (le projet builder est ouvert à tout le réseau,
  # par l'exception de `visible_to`).
  def hub_qui_montre(recording)
    hubs = Current.user.memberships.includes(:hub).map(&:hub)
    hubs = hubs.sort_by { |h| h.id == recording.bucket&.hub_id ? 0 : 1 }
    hubs.find { |h| Recording.visible_to(Current.user, h).active.exists?(recording.id) }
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
