module Api
  module V1
    # 2026-11-04 — « Garder de côté » par jeton : les marques personnelles du
    # PORTEUR sur des messages de la Messagerie, dans le hub du jeton. Comme
    # `/thread_unfollows`, rien ici n'écrit sur un projet : pas de scope
    # `projecto`. Garder un message demande de pouvoir le lire (salon visible,
    # conversation dont on est) ; une marque qui n'est pas à soi répond 404.
    class SavedMessagesController < BaseController
      before_action :set_saved, only: %i[show update destroy task]

      # `status` : open (défaut, la plus récente d'abord) · completed · all.
      def index
        marques = mine.preload(message: :creator)
        marques = case params[:status]
        when "completed" then marques.completed.order(completed_at: :desc)
        when "all" then marques.order(created_at: :desc)
        else marques.open.order(created_at: :desc)
        end
        render json: SavedMessageResource.new(marques.to_a.select(&:message)).serialize
      end

      def show
        render json: SavedMessageResource.new(@saved).serialize
      end

      # `kind` (campfire|ping) et `message_id`. Idempotent : garder de nouveau
      # un message traité le remet à traiter.
      def create
        saved = SavedMessage.keep!(Current.user, Current.hub, message_demande)
        render json: SavedMessageResource.new(saved).serialize, status: :created
      end

      # `saved_message` { completed (booléen) } : traiter ou remettre à traiter.
      def update
        voulu = ActiveModel::Type::Boolean.new.cast(params.require(:saved_message).require(:completed)) || false
        voulu ? @saved.complete! : @saved.reopen!
        render json: SavedMessageResource.new(@saved).serialize
      end

      def destroy
        @saved.destroy!
        head :no_content
      end

      # « Créer une tâche » : le rappel perso de « Mes tâches », et la marque traitée.
      def task
        rappel = @saved.to_reminder!
        render json: { saved_message: SavedMessageResource.new(@saved).serializable_hash,
                       personal_reminder: PersonalReminderResource.new(rappel).serializable_hash }, status: :created
      end

      private

      def mine = SavedMessage.for_owner(Current.user, Current.hub)

      def set_saved
        @saved = mine.find(params[:id])
      end

      def message_demande
        id = params.require(:message_id)
        case params.require(:kind)
        when "campfire"
          ligne = CampfireLine.find(id)
          openable_recordings.where(recordable_type: "Campfire").where.not(status: "trashed").find(ligne.campfire.recording&.id)
          ligne
        when "ping"
          message = PingMessage.find(id)
          PingConversation.for_participant(Current.user, Current.hub).find(message.ping_conversation_id)
          message
        else
          raise ActionController::BadRequest, "kind"
        end
      end
    end
  end
end
