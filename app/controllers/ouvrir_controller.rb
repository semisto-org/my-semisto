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
    when "brouillon" then ouvrir_brouillon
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

  # Les gestes d'écriture que l'onglet Documents v2 confie à la v1, sur un
  # dossier de Docs & fichiers : l'éditeur d'un nouveau document, le formulaire
  # d'un lien cloud, ou le dossier avec son menu « + Nouveau » déjà ouvert
  # (fichier, sous-dossier). L'écran v1 de ces formulaires ne vérifie pas
  # l'écriture avant d'afficher : c'est donc ICI qu'on la demande, au modèle
  # (`Project#writable_by?`). Sans droit d'écrire, on retombe sur la
  # destination ordinaire, le dossier en lecture.
  GESTES_DU_COFFRE = {
    "nouveau_document" => ->(h, r) { h.new_vault_document_path(r) },
    "nouveau_lien" => ->(h, r) { h.new_vault_cloud_link_path(r) },
    "nouveau" => ->(h, r) { h.vault_path(r, nouveau: 1) }
  }.freeze

  # Une tâche ouvre sa liste, la ligne en édition, comme « Mes tâches » v1 ;
  # le reste, sa page ou à défaut son projet, comme la page « Tout ».
  def destination(recording)
    geste = GESTES_DU_COFFRE[params[:geste].to_s]
    if geste && recording.recordable_type == "Vault" && recording.bucket&.writable_by?(Current.user)
      geste.call(helpers, recording)
    elsif recording.recordable_type.in?(%w[Todo Card])
      helpers.my_task_open_path(recording)
    else
      helpers.everything_item_path(recording)
    end
  end

  # Un de MES brouillons (« Continuer la rédaction… » de l'onglet Documents
  # v2) : il vit dans un hub, son éditeur v1 lit celui de la session. Celui
  # d'un autre, ou d'un hub dont je ne suis plus membre, répond 404.
  def ouvrir_brouillon
    brouillon = Current.user.drafts.find_by(id: params[:id])
    hub = brouillon && hub_membre(brouillon.hub_id)
    return head :not_found unless hub

    session[:hub_id] = hub.id
    redirect_to edit_draft_path(brouillon)
  end
end
