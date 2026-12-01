class PingsController < ApplicationController
  before_action :require_hub

  # #889 — la fenêtre du fil de la sidebar, et sa borne haute. La borne existe
  # pour que `?window=99999` reste une requête bornée : l'URL est publique et
  # devinable, et une fenêtre non bornée sur une longue conversation ferait
  # tomber le panneau.
  SIDEBAR_WINDOW = 30
  SIDEBAR_WINDOW_MAX = 200

  # #771 — l'écran plein n'existe plus. Ce qu'il portait (la liste, la recherche,
  # le démarrage d'un ping) vit dans la barre latérale. On redirige plutôt que de
  # laisser un 404 : l'URL a circulé, et un 404 sur un lien qu'on nous a envoyé
  # ne dit pas où aller. La Messagerie (2026-10-05) est désormais leur écran.
  def index
    redirect_to messagerie_path
  end

  def show
    @conversation = my_conversations.active.find(params[:id])
# #871 — LE SEUIL SE CAPTURE AVANT LE MARQUAGE. `mark_read_for` écrase
# `last_read_at` ; lu après, il vaudrait « maintenant » et la frontière des
# nouveaux messages ne pourrait plus JAMAIS s'afficher. Cette ligne est le
# cœur de la fonctionnalité, pas un détail d'ordre.
seuil = @conversation.last_read_at_for(Current.user)
# #872 — et on ne marque pas sur un PRÉCHARGEMENT : survoler n'est pas
# ouvrir. Les deux règles se composent sans se gêner — le seuil se lit
# toujours, le marquage seul est conditionnel.
@conversation.mark_read_for(Current.user) unless requete_speculative?
    @messages = @conversation.ping_messages.dans_le_flux.includes(:creator, :reply_to, :boosts, mentions: :mentioned_user, thread_parent: :creator, thread_replies: :creator, link_preview: { image_attachment: :blob }).order(:created_at)
    @unread_boundary_id = @conversation.unread_boundary_id(messages: @messages.to_a, since: seuil, viewer: Current.user)
    @other_members = pingable_users.where.not(id: @conversation.participants.select(:id))
    @reply_to = @conversation.ping_messages.find_by(id: params[:reply_to])
    @editing_id = params[:edit].to_i
  end

  # Start a 1:1 or group ping (ISC-60). Accepts a single user_id or many user_ids.
  def create
    ids = (Array(params[:user_ids]) + Array(params[:user_id])).map(&:to_i).reject(&:zero?).uniq
    others = pingable_users.where(id: ids)
    return redirect_to(messagerie_path, alert: t("flash.pings.pick_someone")) if others.empty?

    conversation = PingConversation.one_on_one(hub: current_hub, users: [ Current.user, *others ])
    conversation.update!(name: params[:name]) if params[:name].present?
    # Créé DEPUIS la sidebar (leur « + » → « Ping 'em ») : la conversation
    # s'ouvre DANS la sidebar, on ne quitte pas la page où l'on travaille.
    return redirect_to quick_reply_ping_path(conversation) if params[:from] == "sidebar"
    # La Messagerie (2026-10-05) : le « + » des Messages directs ouvre la
    # conversation créée DANS la Messagerie.
    return redirect_to messagerie_ping_path(conversation) if params[:from] == "messagerie"

    redirect_to ping_path(conversation)
  end

  # Rename a group ping, poser ou RETIRER son image de couverture (ISC-71/72).
  # Art. 1074 §5.4 : « cliquer le nom → renommer / uploader une couverture /
  # l'icône corbeille la retire ». Le retrait manquait.
  def update
    conversation = my_conversations.find(params[:id])
    p = params.require(:ping_conversation).permit(:name, :cover, :remove_cover)
    conversation.name = p[:name] if p.key?(:name)
    conversation.cover.attach(p[:cover]) if p[:cover].present?
    conversation.cover.purge_later if p[:remove_cover].present? && conversation.cover.attached?
    conversation.save!
    redirect_to ping_path(conversation)
  end

  # Le sélecteur « Pinguer quelqu'un » de la sidebar (2026-08-17) — leur « + » :
  # un filtre, les personnes pingables, « Pinguer ! ». Rendu hors layout, dans
  # son frame, à la première ouverture seulement.
  def composer
    @members = pingable_users
    render partial: "pings/composer", locals: { members: @members, depuis_messagerie: params[:from] == "messagerie" }
  end

  # ISC-61 (art. 1150) — « Click to open and reply » : la sidebar ouvre la
  # conversation SUR PLACE, dans un Turbo Frame, avec les derniers messages et un
  # composer. Répondre à un ping ne doit pas coûter la page en cours.
  # Marque la conversation lue, comme une ouverture normale (ISC-74).
  def quick_reply
    @conversation = my_conversations.active.find(params[:id])
    # 30 et non 5 (2026-08-17) : le panneau n'est plus un encart de réponse,
    # c'est LA conversation dans la sidebar (leur art. 1074).
    #
    # #889 — …et l'historique au-delà ne renvoie plus à « Ouvrir la
    # conversation ». La fenêtre s'ÉLARGIT sur place : le panneau se re-rend
    # dans son propre cadre Turbo, sans quitter la sidebar — et le composer en
    # cours de saisie ne se perd pas.
    fenetre = [ [ params[:window].to_i, SIDEBAR_WINDOW ].max, SIDEBAR_WINDOW_MAX ].min
    total = @conversation.ping_messages.dans_le_flux.count
    # `reply_to: :creator` préchargé : la citation lit l'auteur du message cité
    # (#889). Sans lui, trente lignes font trente requêtes de plus.
    @messages = @conversation.ping_messages.dans_le_flux.includes(:creator, reply_to: :creator).with_attached_files
                             .order(created_at: :desc).limit(fenetre).reverse
    # La fenêtre suivante, ou nil quand tout est déjà là — nil RETIRE la porte :
    # un lien « messages plus anciens » qui ne ramènerait rien mentirait.
    @fenetre_suivante = (fenetre + SIDEBAR_WINDOW) if total > fenetre && fenetre < SIDEBAR_WINDOW_MAX
    # #871 — même règle qu'en page pleine : le seuil AVANT le marquage. Ici il
    # se lit après le chargement des messages, mais toujours avant `mark_read_for`.
    seuil = @conversation.last_read_at_for(Current.user)
    boundary = @conversation.unread_boundary_id(messages: @messages, since: seuil, viewer: Current.user)
    # #872 — survoler un jeton de la sidebar déclenchait ce préchargement, qui
    # marquait la conversation lue : le marqueur de non-lu et le compteur
    # s'éteignaient sans que personne n'ait rien ouvert. Le trait, lui, se
    # calcule quand même : un préchargement doit rendre le MÊME écran que
    # l'ouverture, sinon le panneau changerait sous les doigts.
    @conversation.mark_read_for(Current.user) unless requete_speculative?
    render partial: "pings/quick_reply",
           locals: { conversation: @conversation, messages: @messages,
                     unread_boundary_id: boundary, fenetre_suivante: @fenetre_suivante }
  end

  # See all files posted in the conversation (ISC-70).
  def files
    @conversation = my_conversations.active.find(params[:id])
    @attachments = ActiveStorage::Attachment
                     .where(record_type: "PingMessage", name: "files", record_id: @conversation.ping_messages.select(:id))
                     .includes(:blob).order(created_at: :desc)
  end

  # Add a person to a group ping (ISC-72).
  def add_member
    conversation = my_conversations.find(params[:id])
    # #890 — le choix vide du menu ··· postait `user_id=""`, `find(nil)` levait,
    # et le geste rendait un 404 : un refus déguisé en page cassée. Le bouton
    # est désormais désactivé tant que personne n'est choisi, mais la garde vit
    # AUSSI ici — ce menu n'est pas le seul chemin vers cette route.
    if params[:user_id].blank?
      return redirect_to ping_path(conversation), alert: t("flash.pings.pick_someone")
    end

    user = pingable_users.find(params[:user_id])
    conversation.add_participant!(user)
    redirect_to ping_path(conversation)
  end

  # Leave a group ping (ISC-72).
  def leave
    conversation = my_conversations.find(params[:id])
    conversation.remove_participant!(Current.user)
    redirect_to messagerie_path, notice: t("flash.pings.left")
  end

  # Archive — removes the conversation for everyone, irreversible (ISC-73).
  def archive
    conversation = my_conversations.find(params[:id])
    conversation.archive!
    redirect_to messagerie_path, notice: t("flash.pings.archived")
  end

  private

  def my_conversations
    current_hub.ping_conversations.joins(:ping_participants).where(ping_participants: { user_id: Current.user.id })
  end

  # ISC-74 — la recherche dans les conversations vivait ici, au service de
  # l'écran plein. Elle est maintenant un filtre CLIENT sur les jetons de la
  # barre (`notifications-sidebar#filterPings`) : la rangée en porte vingt au
  # plus, un aller-retour serveur pour filtrer vingt noms serait du zèle. La
  # requête SQL est retirée plutôt que gardée « au cas où » — du code mort qui
  # a l'air vivant coûte plus cher qu'un code absent.

  # `pingable_users` (ISC-62) vit désormais dans le concern NotificationsSidebar :
  # la sidebar rend « Pinguer quelqu'un » sur toutes les pages (2026-08-17), la
  # règle de permission ne peut donc plus habiter ce seul contrôleur — et deux
  # copies d'une règle de sécurité finissent toujours par diverger.
end
