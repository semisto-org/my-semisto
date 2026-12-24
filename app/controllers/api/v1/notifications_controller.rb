module Api
  module V1
    # ISC-408 — les notifications, scopées au hub comme la sidebar (ISC-195 :
    # aucune fuite inter-hubs), bornées au PORTEUR du jeton : on ne lit ni ne
    # marque jamais celles d'un autre.
    class NotificationsController < BaseController
      LIMIT = 100

      def index
        scope = Notification.where(recipient: Current.user).in_hub(Current.hub).with_mail_of(Current.user, mail: current_api_token.carries?(:mail)).recent
        scope = scope.unread if params[:unread] == "1"
        notifications = scope.offset(params[:offset].to_i).limit(LIMIT).includes(:actor, :recording, :mail_conversation, :mail_review)
        render json: { notifications: notifications.map { |n| serialize(n) } }
      end

      def read
        notification = Notification.where(recipient: Current.user).find(params[:id])
        params[:read] == "0" ? notification.mark_unread! : notification.mark_read!
        render json: { notification: serialize(notification.reload) }
      end

      def read_all
        scope = Notification.where(recipient: Current.user).in_hub(Current.hub).unread
        # `group` : la clé d'un groupe de « Nouveautés pour toi » (le projet), comme
        # le « Tout marquer lu » d'un groupe de la v1 : on ne vide que ce qu'on voit.
        scope = scope.in_group(params[:group]) if params[:group].present?
        count = 0
        scope.find_each { |n| n.mark_read!; count += 1 }
        render json: { marked_read: count }
      end

      # ISC-408 — le « Shhh… » global (ISC-197). Même bascule que l'écran :
      # silencié, le pipeline calme saute ce user (Recording#notify!).
      def silence
        Current.user.silence_notifications!
        render json: { silenced: true }
      end

      def unsilence
        Current.user.unsilence_notifications!
        render json: { silenced: false }
      end

      private

      def serialize(notification)
        {
          id: notification.id,
          kind: notification.kind,
          actor: notification.actor&.full_name, # #1063 (ISC-968 c)
          recording_id: notification.recording_id,
          mail_conversation_id: notification.mail_conversation_id,
          mail_review_id: notification.mail_review_id,
          title: current_api_token.carries?(:mail) || !notification.email? ? notification.title : nil,
          project: notification.recording&.bucket&.name,
          read: notification.read?,
          created_at: notification.created_at
        }
      end
    end
  end
end
