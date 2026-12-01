class NotificationsController < ApplicationController
  before_action :require_hub

  # ISC-45 — Hey! : Pings / Nouveautés pour toi / Précédentes, du hub courant
  # seulement (2026-11-16 : les notifications sont par hub).
  def index
    notifications = Notification.where(recipient: Current.user).in_hub(current_hub).outside_messaging
                                .includes(:actor, recording: :bucket).recent
    @new_for_you = notifications.where(read_at: nil).limit(100)
    @previous = notifications.where.not(read_at: nil).limit(100)
    @pings = PingConversation.where(hub: current_hub).active
                             .joins(:ping_participants).where(ping_participants: { user_id: Current.user.id })
                             .order(updated_at: :desc).limit(20)
  end

  # Vitesse (2026-10-19) — le corps du panneau des notifications, demandé par
  # le frame paresseux de `shared/_notifications_sidebar` à l'ouverture. Les
  # données viennent des mêmes helpers (`NotificationsSidebar`) qu'avant : seul
  # le moment du rendu change.
  def panneau
    render layout: false
  end

  # ISC-196 — mark a single notification read / unread. Owner isolation: a user can
  # only act on their OWN notifications; acting on someone else's returns 404 (the
  # scoped lookup simply never finds it), never raises.
  def update
    @notification = Notification.where(recipient: Current.user).find_by(id: params[:id])
    return head :not_found unless @notification

    @lue = params[:read].to_s != "0"
    @lue ? @notification.mark_read! : @notification.mark_unread!
    # #1261 — `UnreadTally.for` et non le helper mémoïsé : la notification vient
    # de changer d'état, un compteur lu avant le geste serait faux d'un.
    @tally = UnreadTally.for(Current.user, current_hub)

    respond_to do |format|
      # ISC-1350 — marquer lu depuis la sidebar ne recharge PAS la page : la
      # ligne change de section sur place et le panneau reste ouvert. Le
      # `redirect_back` rejouait toute la page, fermait la sidebar et faisait
      # perdre l'endroit où l'on était — pour un geste dont le seul effet visible
      # tient en une ligne qui bouge.
      # `turbo_stream` AVANT `html` : une requête Turbo accepte les deux formats,
      # c'est l'ordre du `respond_to` qui tranche (piège mesuré sur ce projet).
      format.turbo_stream
      # Le chemin sans JS garde son flash : là, le déplacement de la ligne ne se
      # voit qu'après le rechargement, et rien d'autre ne dirait que le geste a
      # porté.
      format.html { redirect_back fallback_location: notifications_path, notice: t("flash.notifications.updated") }
    end
  end

  # ISC-1351 — « Tout marquer lu » ne recharge rien non plus.
  # 2026-11-16 — PAR HUB, et éventuellement PAR PROJET (`group`, la clé d'un
  # groupe de « Nouveautés pour toi ») : on ne vide que ce qu'on voit. Avant, le
  # geste lisait aussi les notifications des autres hubs, sans les montrer.
  def read_all
    @group = params[:group].presence
    portee = Notification.where(recipient: Current.user, read_at: nil).in_hub(current_hub)
    portee = portee.in_group(@group) if @group
    # Les lignes concernées AVANT le geste : c'est d'elles qu'est faite la
    # réponse, et `update_all` ne les retrouverait plus après coup. Ordre
    # CROISSANT parce que chacune part en `prepend` : la dernière posée finit en
    # tête de « Précédentes », donc la plus récente.
    @lues = portee.outside_messaging.includes(:actor, recording: :bucket)
                  .order(created_at: :asc).to_a
    portee.update_all(read_at: Time.current)
    # #804 — `update_all` ne déclenche aucun callback : le badge se diffuse ici,
    # sinon les autres onglets gardent leur compteur jusqu'au rechargement.
    Notification.broadcast_count_to(Current.user, Current.hub)
    if @group
      Notification.broadcast_group_cleared_to(Current.user, Current.hub, @group)
    else
      Notification.broadcast_new_for_you_cleared_to(Current.user, Current.hub)
    end
    @tally = UnreadTally.for(Current.user, current_hub)

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_back fallback_location: notifications_path, notice: t("flash.notifications.all_read") }
    end
  end

  # « Consommer, c'est lire » (parité sidebar, 2026-08-17) : suivre une
  # notification la marque LUE puis mène à ce dont elle parle — chez eux une
  # ligne cliquée ne reste jamais « non lue ». Même isolation que `update` :
  # la recherche scopée ne trouve jamais la notification d'un autre.
  def open
    notification = Notification.where(recipient: Current.user).find_by(id: params[:id])
    return head :not_found unless notification

    # #872 — pas sur un préchargement. Suivre une notification la marque lue ;
    # SURVOLER un lien n'est pas le suivre. Sans cette garde, le préchargement
    # de Turbo la marquait lue et sa diffusion `remove` l'effaçait sous le
    # curseur, avant lecture.
    notification.mark_read! unless requete_speculative?
    return redirect_to notifications_path unless notification.recording

    # `everything_item_path` est un helper de vue (EverythingHelper) : on
    # l'appelle par `helpers` — même table de deep-links, aucune copie.
    redirect_to helpers.everything_item_path(notification.recording)
  end
end
