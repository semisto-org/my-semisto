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
    when "project" then ouvrir_projet
    when "notification" then ouvrir_notification
    when "new_message" then ouvrir_nouveau_message
    when "draft" then ouvrir_brouillon
    when "saved_message" then ouvrir_message_garde
    when "mail" then open_mail_conversation
    when "mail-review" then open_mail_review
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
    # L'accueil du projet et ses Rapports existent en React (`/app/projects/:id`,
    # `/app/projects/:id/reporting`). Une session Academy garde sa page v1.
    if projet.kind == "academy"
      redirect_to params[:to] == "reporting" ? project_reporting_path(projet) : project_path(projet)
    else
      redirect_to params[:to] == "reporting" ? "/app/projects/#{projet.id}/reporting" : "/app/projects/#{projet.id}"
    end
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

  # « Voir le message » d'un rappel de « Mes tâches » né d'un message gardé de côté : le message vit dans le
  # canal d'un hub, que `SavedMessagesController#show` lit dans le hub de la session. Seul MON message gardé
  # s'ouvre, dans l'un de mes hubs ; le message d'un autre, ou d'un hub qui n'est plus le mien, répond 404.
  def ouvrir_message_garde
    garde = SavedMessage.where(user: Current.user).find_by(id: params[:id])
    hub = garde && hub_membre(garde.hub_id)
    return head :not_found unless hub

    session[:hub_id] = hub.id
    redirect_to saved_message_path(garde)
  end

  # Les portes `/open/messagerie/:hub` (les vues « Gardés de côté », « Fils »,
  # « Nouveau message direct »), puis `/ouvrir/salon` et `/ouvrir/ping` (le lien
  # « Ancienne version » d'une conversation) sont retirées : la v2 a tous ces
  # gestes, et aucun e-mail ni aucune notification ne les emprunte.

  # A conversation of the Mail space, in the hub its mailbox belongs to. 404
  # without the lens there, as for one that does not exist.
  def open_mail_conversation(conversation = MailConversation.find_by(id: params[:id]), comments: params[:to] == "comments")
    hub = conversation && hub_membre(conversation.mailbox.hub_id)
    return head :not_found unless hub && Current.user.granted?("mail", hub: hub)
    return head :not_found unless MailSpace.new(user: Current.user, hub: hub, private: !impersonating?).readable.exists?(conversation.id)

    session[:hub_id] = hub.id
    redirect_to MailNotice.screen_path(conversation, comments: comments)
  end

  # A new email that a colleague reads before it leaves.
  def open_mail_review(review = MailReview.find_by(id: params[:id]))
    hub = review && hub_membre(review.mailbox.hub_id)
    return head :not_found unless hub && Current.user.granted?("mail", hub: hub)

    session[:hub_id] = hub.id
    redirect_to review.mail_conversation ? MailNotice.screen_path(review.mail_conversation) : MailNotice.review_path(review)
  end

  # Une mention : comme `notifications#open` en v1, la suivre la marque lue
  # (jamais sur un préchargement), puis mène à ce dont elle parle.
  def ouvrir_notification
    notification = Notification.where(recipient: Current.user).find_by(id: params[:id])
    return head :not_found unless notification && hub_membre(notification.hub_id)

    notification.mark_read! unless requete_speculative?
    return open_mail_conversation(notification.mail_conversation, comments: notification.kind.in?(MailNotice::SAID)) if notification.mail_conversation
    return open_mail_review(notification.mail_review) if notification.mail_review

    recording = notification.recording
    hub = recording && hub_qui_montre(recording)
    session[:hub_id] = (hub || hub_membre(notification.hub_id)).id
    redirect_to hub ? (LienV2.app_url_path(recording) || helpers.everything_item_path(recording)) : notifications_path
  end

  # Le hub d'où la personne voit ce recording : celui de son projet d'abord,
  # sinon un autre de ses hubs (le projet builder est ouvert à tout le réseau,
  # par l'exception de `visible_to`).
  #
  # Un objet ARCHIVÉ s'ouvre aussi : la v1 sert une liste ou un message archivé
  # (bandeau « archivé », bouton Restaurer), et c'est souvent pour ce geste-là
  # que la v2 renvoie vers elle. Seul un objet à la corbeille répond 404.
  STATUTS_OUVRABLES = %w[active archived].freeze

  def hub_qui_montre(recording)
    hubs = Current.user.memberships.includes(:hub).map(&:hub)
    hubs = hubs.sort_by { |h| h.id == recording.bucket&.hub_id ? 0 : 1 }
    hubs.find { |h| Recording.openable_by(Current.user, h).where(status: STATUTS_OUVRABLES).exists?(recording.id) }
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
    "new_document" => ->(h, r) { h.new_vault_document_path(r) },
    "new_link" => ->(h, r) { h.new_vault_cloud_link_path(r) },
    "new" => ->(h, r) { h.vault_path(r, nouveau: 1, ancienne: 1) },
    # « Télécharger ce dossier » de l'écran React : le zip se fabrique par la route v1 (`vaults#download`), qui
    # purge l'archive partagée puis la reconstruit. Demander est un geste d'écriture : un lecteur retombe sur le dossier.
    "download" => ->(h, r) { h.download_vault_path(r) }
  }.freeze

  # Une tâche ouvre sa liste, la ligne en édition, comme « Mes tâches » v1 ;
  # une rétrospective, l'étape demandée par l'écran v2 (`?step=`, seulement
  # une étape qu'elle a : `RetrospectivesController#show` lit le même
  # paramètre) ; tout type dont l'écran React existe (`LienV2`), cet écran ;
  # le reste, sa page v1 ou à défaut son projet, comme la page « Tout ».
  def destination(recording)
    # `?intent=`; the former `?geste=` and its French values still work.
    geste = GESTES_DU_COFFRE[LegacyPathRedirect.current_params(request.query_parameters)["intent"].to_s]
    if geste && recording.recordable_type == "Vault" && recording.bucket&.writable_by?(Current.user)
      geste.call(helpers, recording)
    elsif recording.recordable_type == "Retrospective" && (step = params[:step].to_s.presence_in(recording.recordable.steps))
      # La rétro React lit la même étape demandée (`?step=`).
      chemin = LienV2.app_url_path(recording)
      "#{chemin}#{chemin.include?('?') ? '&' : '?'}#{{ step: step }.to_query}"
    elsif params[:ancienne].present? && recording.recordable_type == "Upload"
      # « Modifier dans l'ancienne version » de l'écran React d'un fichier (notes à pièce jointe,
      # remplacement de plus de 100 Mo) : la page v1, que `?ancienne=1` garde servie. Le hub est celui
      # que la porte vient de poser.
      helpers.upload_path(recording, ancienne: 1)
    elsif (react = LienV2.app_url_path(recording))
      # L'écran React existe (table `LienV2::CHEMINS`) : on y va. Le hub vient
      # d'être posé dans la session, que l'écran lit.
      react
    elsif recording.recordable_type.in?(%w[Todo Card])
      helpers.my_task_open_path(recording)
    else
      chemin = helpers.everything_item_path(recording)
      # Un type sans page propre se replie sur son projet : dont l'accueil est l'écran React, qui
      # renverrait ici (carte « Mis en avant »). `?ancienne=1` garde la page v1 du projet servie : pas de boucle.
      recording.bucket && chemin == helpers.project_path(recording.bucket) ? helpers.project_path(recording.bucket, ancienne: 1) : chemin
    end
  end
end
