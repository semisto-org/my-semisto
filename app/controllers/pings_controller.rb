class PingsController < ApplicationController
  before_action :require_hub

  # 2026-12 (décision Michael, 2026-12-04) : l'écran plein, la page d'une
  # conversation, ses fichiers et la réponse rapide de la barre latérale sont
  # RETIRÉS, la Messagerie les remplace. Leurs adresses redirigent (cf.
  # `config/routes.rb`). Restent les gestes qu'appellent encore les boutons
  # « Écrire à… » et la Messagerie v1 (`/messaging`).

  # Start a 1:1 or group ping (ISC-60). Accepts a single user_id or many user_ids.
  def create
    ids = (Array(params[:user_ids]) + Array(params[:user_id])).map(&:to_i).reject(&:zero?).uniq
    others = pingable_users.where(id: ids)
    return redirect_to(messagerie_path, alert: t("flash.pings.pick_someone")) if others.empty?

    conversation = PingConversation.one_on_one(hub: current_hub, users: [ Current.user, *others ])
    conversation.update!(name: params[:name]) if params[:name].present?
    # La Messagerie (2026-10-05) : le « + » des Messages directs ouvre la
    # conversation créée DANS la Messagerie.
    return redirect_to messagerie_ping_path(conversation) if params[:from] == "messagerie"

    redirect_to Messagerie::Liens.direct(conversation)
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
    redirect_to messagerie_ping_path(conversation)
  end

  # Le sélecteur « Pinguer quelqu'un » de la sidebar (2026-08-17) — leur « + » :
  # un filtre, les personnes pingables, « Pinguer ! ». Rendu hors layout, dans
  # son frame, à la première ouverture seulement.
  def composer
    @members = pingable_users
    render partial: "pings/composer", locals: { members: @members }
  end

  # Add a person to a group ping (ISC-72).
  def add_member
    conversation = my_conversations.find(params[:id])
    # #890 — le choix vide du menu ··· postait `user_id=""`, `find(nil)` levait,
    # et le geste rendait un 404 : un refus déguisé en page cassée. Le bouton
    # est désormais désactivé tant que personne n'est choisi, mais la garde vit
    # AUSSI ici — ce menu n'est pas le seul chemin vers cette route.
    if params[:user_id].blank?
      return redirect_to messagerie_ping_path(conversation), alert: t("flash.pings.pick_someone")
    end

    user = pingable_users.find(params[:user_id])
    conversation.add_participant!(user)
    redirect_to messagerie_ping_path(conversation)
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
