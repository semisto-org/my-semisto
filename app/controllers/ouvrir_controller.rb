# v2, la porte d'un lien de l'app web vers un écran v1.
#
# La couche perso de la v2 n'a pas de hub courant (décision 2026-11-30) : une
# tâche de Catalunya s'affiche à côté d'une tâche de Wallonie. Les écrans v1,
# eux, lisent le hub de la session. Un lien direct vers la tâche catalane,
# ouvert depuis une session wallonne, tomberait donc sur un 404.
#
# Cette porte trouve le hub de l'objet, vérifie que la personne a le droit de
# l'ouvrir LÀ (`openable_by` : ce qu'on peut faire OU lire, la porte des pages
# v1 elles-mêmes), pose ce hub dans la session et redirige vers l'écran v1. Un
# projet sur invitation dont on n'est pas membre s'ouvre donc en lecture, comme
# en v1 et dans « Tous les projets » (décision de Michael, 2026-12-01) ; une
# session Academy, non. Un objet fermé répond 404, comme un objet qui n'existe
# pas : la porte ne dit rien de ce qu'on ne voit pas.
class OuvrirController < ApplicationController
  skip_before_action :require_hub, raise: false

  def show
    case params[:type]
    when "recording" then ouvrir_recording
    when "projet" then ouvrir_projet
    when "notification" then ouvrir_notification
    when "nouveau_message" then ouvrir_nouveau_message
    when "brouillon" then ouvrir_brouillon
    when "salon" then ouvrir_salon
    when "ping" then ouvrir_ping
    when "messagerie" then ouvrir_messagerie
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
    return head :not_found unless hub && Project.openable_by(Current.user, hub).exists?(projet.id)

    session[:hub_id] = hub.id
    # La carte « Rapports » de l'accueil v2 : l'outil n'a pas de racine, il
    # vit sous le projet (`ProjectsHelper#tool_destination`). Même garde.
    redirect_to params[:vers] == "rapports" ? project_reporting_path(projet) : project_path(projet)
  end

  # « Nouveau message » de l'onglet Messages v2 : l'écran de rédaction v1 du
  # tableau, dans son hub. C'est un geste d'ÉCRITURE : la porte garde donc la
  # règle d'écriture (`Project.accessible_to`, celle de `writable_by?`), pas
  # la lecture élargie d'`openable_by`. Un tableau en lecture seule, jeté ou
  # d'un hub qui n'est pas le mien répond 404. La publication reste gardée
  # par le modèle.
  def ouvrir_nouveau_message
    tableau = Recording.active.find_by(id: params[:id], recordable_type: "MessageBoard")
    hub = tableau && hub_membre(tableau.bucket&.hub_id)
    return head :not_found unless hub && Project.accessible_to(Current.user, hub).exists?(tableau.bucket_id)

    session[:hub_id] = hub.id
    redirect_to new_message_board_message_path(tableau)
  end

  # « Continuer la rédaction » des onglets Messages et Documents v2 : MON brouillon, rouvert
  # dans l'éditeur v1 de son hub (`DraftsController` le cherche dans le hub de
  # la session). Le brouillon d'un autre, ou d'un hub qui n'est plus le mien,
  # répond 404.
  def ouvrir_brouillon
    brouillon = Current.user.drafts.find_by(id: params[:id])
    hub = brouillon && hub_membre(brouillon.hub_id)
    return head :not_found unless hub

    session[:hub_id] = hub.id
    redirect_to edit_draft_path(brouillon)
  end

  # La Messagerie v2 choisit son hub (`?hub=`) ; la Messagerie v1 lit celui de
  # la session. Un salon, avec en option le fil d'une de ses lignes (`fil`) :
  # mêmes gardes que `MessagerieController#salon` (`openable_by`, pas à la
  # corbeille, Chat non éteint par le hub). La ligne du fil est cherchée par
  # l'écran v1 DANS ce salon : un id d'ailleurs y est un 404.
  def ouvrir_salon
    salon = Recording.find_by(id: params[:id], recordable_type: "Campfire")
    hub = salon && hub_membre(salon.bucket&.hub_id)
    ouvrable = hub && Recording.openable_by(Current.user, hub).where.not(status: "trashed").exists?(salon.id) &&
               Tool.disabled_kinds_for(hub).exclude?(salon.tool_kind)
    return head :not_found unless ouvrable

    session[:hub_id] = hub.id
    fil = params[:fil].to_s[/\A\d+\z/]
    redirect_to fil ? messagerie_salon_fil_path(salon, fil) : messagerie_salon_path(salon)
  end

  # Une de MES conversations actives (`PingConversation.for_participant`).
  def ouvrir_ping
    conversation = PingConversation.find_by(id: params[:id])
    hub = conversation && hub_membre(conversation.hub_id)
    return head :not_found unless hub && PingConversation.for_participant(Current.user, hub).exists?(conversation.id)

    session[:hub_id] = hub.id
    fil = params[:fil].to_s[/\A\d+\z/]
    redirect_to fil ? messagerie_ping_fil_path(conversation, fil) : messagerie_ping_path(conversation)
  end

  # Une vue de la Messagerie v1 dans un de mes hubs (`id` = le hub) : « Gardés
  # de côté », « Fils », ou la liste (pour démarrer un message direct).
  VUES_MESSAGERIE = { "saved" => :messagerie_saved_path, "threads" => :messagerie_fils_path }.freeze

  def ouvrir_messagerie
    hub = hub_membre(params[:id])
    return head :not_found unless hub

    session[:hub_id] = hub.id
    vue = VUES_MESSAGERIE[params[:vue].to_s]
    redirect_to vue ? helpers.public_send(vue) : messagerie_path(liste: 1)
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
    hubs.find { |h| Recording.openable_by(Current.user, h).active.exists?(recording.id) }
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
end
