module Api
  module V1
    # Parité interface ↔ API — LES MESSAGES D'UN PING, après leur envoi.
    #
    # Jumeau de `PingMessagesController` (écran) : corriger ou retirer SON
    # message (`PingMessage#owned_by?`), booster un message (`PingMessage#boost!`,
    # qui notifie son auteur) et retirer un boost qu'on a le droit de retirer
    # (`Boost#removable_by?`). La conversation est cherchée parmi les MIENNES,
    # dans le hub courant : celle d'un autre est un 404.
    # Poster un message se fait par `POST /pings/{id}/messages` (déjà là).
    class PingMessagesController < BaseController
      def update
        message = find_message
        return render_error("forbidden", :forbidden) unless message.owned_by?(Current.user)

        # Comme l'écran (`ping_messages#update`) : le riche s'il est envoyé, sinon le texte.
        message.update!(params[:rich_body].present? ? { rich_body: params[:rich_body] } : { body: params.require(:body) })
        render json: { message: serialize(message.reload) }
      end

      def destroy
        message = find_message
        return render_error("forbidden", :forbidden) unless message.owned_by?(Current.user)

        message.destroy!
        head :no_content
      end

      def boost
        message = find_message
        message.boost!(booster: Current.user, content: params[:content].to_s.strip.presence || "🙌")
        render json: { message: serialize(message.reload) }, status: :created
      end

      def unboost
        message = find_message
        boost = message.boosts.find(params.require(:boost_id))
        return render_error("forbidden", :forbidden) unless boost.removable_by?(Current.user)

        boost.destroy!
        render json: { message: serialize(message.reload) }
      end

      # #1445 : l'auteur retire l'aperçu de son lien (`ping_messages#masquer_apercu`).
      def hide_preview
        message = find_message
        return render_error("forbidden", :forbidden) unless message.owned_by?(Current.user)

        message.masquer_apercu!
        head :no_content
      end

      private

      def find_message
        PingConversation.where(hub: Current.hub)
                        .where(id: PingParticipant.where(user: Current.user).select(:ping_conversation_id))
                        .find(params[:ping_id])
                        .ping_messages.find(params[:id])
      end

      def serialize(message)
        {
          id: message.id, body: message.body, author_id: message.creator_id,
          reply_to_id: message.reply_to_id, created_at: message.created_at,
          boosts: message.boosts.map { |b| { id: b.id, content: b.content, booster_id: b.booster_id } }
        }
      end
    end
  end
end
