class PingsController < ApplicationController
  before_action :require_hub

  # 2026-12 (décision Michael, 2026-12-04) : l'écran plein, la page d'une
  # conversation, ses fichiers et la réponse rapide de la barre latérale sont
  # RETIRÉS, la Messagerie les remplace ; puis la Messagerie v1 elle-même, et avec
  # elle renommer, ajouter, quitter, archiver et le sélecteur « + » (la Messagerie
  # React les fait par `/api/v1/pings`). Leurs adresses redirigent (cf.
  # `config/routes.rb`). Reste ce qu'appellent les boutons « Écrire à… ».

  # Start a 1:1 or group ping (ISC-60). Accepts a single user_id or many user_ids.
  def create
    ids = (Array(params[:user_ids]) + Array(params[:user_id])).map(&:to_i).reject(&:zero?).uniq
    others = pingable_users.where(id: ids)
    return redirect_to(MessagingHub::Links.accueil, alert: t("flash.pings.pick_someone")) if others.empty?

    conversation = PingConversation.one_on_one(hub: current_hub, users: [ Current.user, *others ])
    conversation.update!(name: params[:name]) if params[:name].present?
    redirect_to MessagingHub::Links.direct(conversation)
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
