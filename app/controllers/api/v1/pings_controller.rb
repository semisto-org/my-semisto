module Api
  module V1
    # ISC-408 — les pings : MES conversations 1:1 et de groupe, scopées hub.
    # Créer poste vers un ensemble EXACT de personnes (find-or-create idempotent
    # du modèle) ; l'archive est irréversible, comme à l'écran — re-pinguer les
    # mêmes gens ouvre une conversation neuve.
    class PingsController < BaseController
      def index
        conversations = my_conversations.where(archived_at: nil).order(updated_at: :desc)
          .includes(:participants).limit(100)
        render json: { pings: conversations.map { |conversation| serialize(conversation) } }
      end

      def show
        conversation = my_conversations.find(params[:id])
        messages = conversation.ping_messages
        # #1444 — `thread_parent_id` donné : les réponses de CE fil seulement.
        messages = messages.where(thread_parent_id: params[:thread_parent_id]) if params[:thread_parent_id].present?
        messages = messages.order(created_at: :desc).offset(params[:offset].to_i).limit(100).includes(:creator)
        render json: {
          ping: serialize(conversation),
          messages: messages.map { |m|
            { id: m.id, body: m.body, author: m.creator&.full_name, author_id: m.creator_id, created_at: m.created_at,
              thread_parent_id: m.thread_parent_id, also_in_channel: m.also_in_channel,
              thread_replies_count: m.thread_replies_count, last_thread_reply_at: m.last_thread_reply_at }
          }
        }
      end

      def create
        user_ids = Array(params.require(:user_ids)).map(&:to_i)
        users = Current.hub.users.where(id: user_ids).to_a
        return render_error("users_not_in_hub", :unprocessable_content) if users.size != user_ids.uniq.size

        # ISC-627 (art. 1074 §5.1) — la règle de permission s'applique ICI aussi.
        # Elle ne vivait que dans la sidebar : un non-admin pouvait, par l'API,
        # pinguer n'importe qui du hub — y compris des gens avec qui il ne partage
        # aucun projet. Même source que l'écran (`User.pingable_by`), pas une
        # seconde implémentation qui divergerait au premier changement.
        pingables = User.pingable_by(Current.user, Current.hub).pluck(:id).to_set
        unless users.all? { |u| pingables.include?(u.id) }
          return render_error("users_not_pingable", :forbidden)
        end
        conversation = PingConversation.one_on_one(hub: Current.hub, users: users + [ Current.user ])
        message = conversation.ping_messages.create!(creator: Current.user, body: params.require(:body))
        render json: { ping: serialize(conversation), message: { id: message.id, body: message.body } }, status: :created
      end

      # Parité interface ↔ API — `reply_to_id` : répondre À un message, comme le
      # composer de l'écran (`PingMessagesController#create`). Le message cité est
      # cherché DANS la conversation : un id d'ailleurs est ignoré, jamais suivi.
      def reply
        conversation = my_conversations.where(archived_at: nil).find(params[:id])
        reply_to = conversation.ping_messages.find_by(id: params[:reply_to_id].presence)
        # #1444 — répondre dans un fil : la racine est cherchée DANS la conversation.
        racine = conversation.ping_messages.find_by(id: params[:thread_parent_id].presence)
        return render_error("thread_parent_not_found", :unprocessable_content) if params[:thread_parent_id].present? && racine.nil?

        message = conversation.ping_messages.create!(creator: Current.user, body: params.require(:body),
                                                     reply_to_id: reply_to&.id, thread_parent: racine,
                                                     also_in_channel: params.fetch(:also_in_channel, true).to_s != "false")
        render json: { message: { id: message.id, body: message.body, reply_to_id: message.reply_to_id,
                                  thread_parent_id: message.thread_parent_id, also_in_channel: message.also_in_channel,
                                  created_at: message.created_at } }, status: :created
      end

      def archive
        conversation = my_conversations.find(params[:id])
        conversation.archive!
        render json: { ping: serialize(conversation.reload) }
      end

      # Parité interface ↔ API — RENOMMER une conversation (`PingsController#update`,
      # le nom seul ; la couverture a sa propre route, `cover`).
      def rename
        conversation = my_conversations.find(params[:id])
        conversation.update!(name: params.require(:name).to_s)
        render json: { ping: serialize(conversation.reload) }
      end

      # Parité interface ↔ API — AJOUTER quelqu'un (`PingsController#add_member`).
      # Même source de permission que la création : `User.pingable_by`.
      def add_member
        conversation = my_conversations.find(params[:id])
        user = User.pingable_by(Current.user, Current.hub).find_by(id: params.require(:user_id))
        return render_error("users_not_pingable", :forbidden) unless user

        conversation.add_participant!(user)
        render json: { ping: serialize(conversation.reload) }
      end

      # Parité interface ↔ API — QUITTER la conversation (`PingsController#leave`).
      def leave
        conversation = my_conversations.find(params[:id])
        conversation.remove_participant!(Current.user)
        head :no_content
      end

      # Parité interface ↔ API : l'IMAGE DE COUVERTURE d'un groupe (`PingsController#update`,
      # ISC-71) : PATCH pose ou remplace, DELETE retire. L'image arrive par
      # l'envoi direct (`POST /direct_uploads`, son `signed_id` dans `cover`).
      # Comme à l'écran, seul un groupe en a une : une conversation à deux
      # s'identifie par la personne. Une image que la v1 sait réduire, rien d'autre.
      def cover
        conversation = my_conversations.find(params[:id])
        return render_error("not_a_group", :unprocessable_content) unless conversation.group?

        blob = ApiDirectUpload.blob_for!(params.require(:cover), user: Current.user, hub: Current.hub)
        return render_error("not_an_image", :unprocessable_content) unless blob.image? && blob.variable?

        conversation.cover.attach(blob)
        render json: { ping: serialize(conversation.reload) }
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content)
      end

      def remove_cover
        conversation = my_conversations.find(params[:id])
        return render_error("not_a_group", :unprocessable_content) unless conversation.group?

        conversation.cover.purge_later if conversation.cover.attached?
        render json: { ping: serialize(conversation.reload) }
      end

      private

      # Une conversation archivée l'est pour tout le monde (ISC-73) : on n'y
      # renomme, n'ajoute ni ne quitte plus rien, comme à l'écran (`active`).
      def my_conversations
        PingConversation.active.where(hub: Current.hub)
          .where(id: PingParticipant.where(user: Current.user).select(:ping_conversation_id))
      end

      def serialize(conversation)
        {
          id: conversation.id,
          name: conversation.name,
          archived: conversation.archived_at.present?,
          cover: conversation.cover.attached?,
          participants: conversation.participants.map { |u| { id: u.id, name: u.full_name } }
        }
      end
    end
  end
end
