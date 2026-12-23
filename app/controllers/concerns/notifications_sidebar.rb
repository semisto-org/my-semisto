# Prepares the data for the "Pings + Notifications" overlay sidebar (ISC-191→200,
# Basecamp article 1150). The sidebar is rendered in the shell (layout) on every
# internal page, so the data is computed lazily via helper methods rather than in
# each controller action. Everything is strictly scoped to Current.user and
# Current.hub — no cross-hub leak (ISC-195).
module NotificationsSidebar
  extend ActiveSupport::Concern

  included do
    helper_method :sidebar_pings, :sidebar_ping_unread_counts,
                  :sidebar_new_for_you, :sidebar_previous,
                  :pingable_users
  end

  private

  # Recent ping conversations the current user takes part in, in the current hub.
  def sidebar_pings
    return @sidebar_pings if defined?(@sidebar_pings)
    @sidebar_pings =
      if Current.user && Current.hub
        PingConversation.where(hub: Current.hub).active
                        .joins(:ping_participants).where(ping_participants: { user_id: Current.user.id })
                        # #1056 — `:participants` EN PLUS de `ping_participants`.
                        # Ce sont deux associations distinctes : précharger la
                        # seconde ne préchargeait pas la première, et chaque jeton
                        # rappelait `conv.participants` (le visage, le titre, le
                        # compte d'humains) — une requête par conversation, six
                        # pour une rangée de six. Le non-lu est agrégé en une
                        # requête ; ce voisin-là le serait resté sans ça.
                        .includes(:participants, ping_participants: :user)
                        # #869 — le jeton lit `cover.attached?` : sans ce préchargement,
                        # la rangée coûtait une requête d'attachement par conversation.
                        .with_attached_cover
                        .order(updated_at: :desc).limit(20)
      else
        PingConversation.none
      end
  end

  # #1056 — le non-lu de TOUTE la rangée, calculé une fois. La vue lisait
  # `conv.unread_for?(Current.user)` dans sa boucle : deux requêtes par jeton,
  # jusqu'à quarante pour une rangée pleine, et pas un chiffre au bout — juste
  # un booléen. Un seul `GROUP BY` rend les deux (le fait ET le nombre).
  def sidebar_ping_unread_counts
    return @sidebar_ping_unread_counts if defined?(@sidebar_ping_unread_counts)
    @sidebar_ping_unread_counts = PingConversation.unread_message_counts_for(Current.user, sidebar_pings)
  end

  # Unread notifications in the current hub (pushed items only — directed notifications).
  def sidebar_new_for_you
    return @sidebar_new_for_you if defined?(@sidebar_new_for_you)
    @sidebar_new_for_you = scoped_notifications.where(read_at: nil).limit(100)
  end

  # Already-read notifications in the current hub.
  def sidebar_previous
    return @sidebar_previous if defined?(@sidebar_previous)
    @sidebar_previous = scoped_notifications.where.not(read_at: nil).limit(100)
  end

  def scoped_notifications
    return Notification.none unless Current.user && Current.hub
    Notification.where(recipient: Current.user)
                .in_hub(Current.hub)
                .outside_messaging
                .with_mail_of(Current.user)
                .includes(:actor, recording: :bucket)
                .recent
  end

  # Permissions de ping (ISC-62), REMONTÉES ici depuis PingsController le
  # 2026-08-17 : la sidebar rend « Pinguer quelqu'un » sur toutes les pages, la
  # règle doit donc vivre là où tous les contrôleurs la trouvent — une seule
  # copie. Admins : tout le hub ; membres : les personnes d'un projet partagé,
  # plus les admins du hub, plus Nova (ISC-83 — la coéquipière IA est pingable
  # par tout membre, même sans projet commun).
  # ISC-627 — la règle (art. 1074 §5.1) a DÉMÉNAGÉ sur le modèle
  # (`User.pingable_by`). Elle vivait ici, dans la couche qui rend les écrans,
  # pendant que l'API acceptait n'importe quel membre du hub : une permission
  # écrite côté vue est une permission que l'API contourne. Ce qui reste ici est
  # la commodité d'appel — une seule implémentation, deux appelants.
  def pingable_users = User.pingable_by(Current.user, current_hub)
end
