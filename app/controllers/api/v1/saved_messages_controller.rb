module Api
  module V1
    # 2026-11-04 — « Garder de côté » par jeton : les marques personnelles du
    # PORTEUR sur des messages de la Messagerie, dans le hub du jeton. Comme
    # `/thread_unfollows`, rien ici n'écrit sur un projet : pas de scope
    # `projecto`. Garder un message demande de pouvoir le lire (salon visible,
    # conversation dont on est) ; une marque qui n'est pas à soi répond 404.
    class SavedMessagesController < BaseController
      GARDES_MAX = MessagerieController::GARDES_MAX

      before_action :set_saved, only: %i[show update destroy task]

      # `status` : open (défaut, la plus récente d'abord) · completed · all.
      def index
        # Comme la vue v1, une liste bornée ; le salon et son projet préchargés
        # (`channel_name` et `lisibles` les lisent pour chaque marque).
        marques = mine.preload(message: [ :creator, { campfire: { recording: :bucket } } ])
        marques = case params[:status]
        when "completed" then marques.completed.order(completed_at: :desc)
        when "all" then marques.order(created_at: :desc)
        else marques.open.order(created_at: :desc)
        end
        render json: SavedMessageResource.new(lisibles(marques.limit(GARDES_MAX).to_a)).serialize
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

      # Une marque dont le canal m'est devenu illisible se tait comme dans
      # l'index : ni lecture, ni traitement, ni tâche (qui renverraient son
      # extrait vivant). Seul le retrait reste permis, pour faire le ménage.
      def set_saved
        @saved = mine.find(params[:id])
        raise ActiveRecord::RecordNotFound if action_name != "destroy" && lisibles([ @saved ]).empty?
      end

      # Comme la vue v1 (`messagerie#saved`) : un message dont le canal m'est
      # devenu inaccessible se tait. Sa marque reste, il revient avec l'accès ;
      # l'API ne montre pas plus que l'écran (relecture de la PR 3 v2).
      def lisibles(marques)
        marques = marques.select(&:message)
        lignes, directs = marques.map(&:message).partition { |m| m.is_a?(CampfireLine) }
        salons = openable_recordings.where(recordable_type: "Campfire", recordable_id: lignes.map(&:campfire_id).uniq)
                                    .where.not(status: "trashed").pluck(:recordable_id).to_set
        conversations = PingConversation.for_participant(Current.user, Current.hub)
                                        .where(id: directs.map(&:ping_conversation_id).uniq).pluck(:id).to_set
        marques.select do |s|
          m = s.message
          m.is_a?(CampfireLine) ? salons.include?(m.campfire_id) : conversations.include?(m.ping_conversation_id)
        end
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
