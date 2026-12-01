module Api
  module V1
    # Parité interface ↔ API — LES BOTS D'UN SALON (#49), par jeton.
    #
    # Jumeau de `ChatbotsController` (écran) : lister, créer (nom + service),
    # renommer / mettre en pause (`active`), régénérer le secret
    # (`Chatbot#regenerate_token`), supprimer. Le salon est résolu comme à
    # l'écran, parmi les recordings VISIBLES (`visible_recordings`) : un salon
    # d'un projet où l'on n'est pas, ou d'un autre hub, est un 404.
    #
    # Le `token` d'un bot est le secret de son webhook ENTRANT — celui qui permet
    # de poster dans le salon au nom du bot. L'écran le montre à quiconque gère
    # les bots du salon ; l'API le rend aux mêmes, à la création et à la
    # régénération seulement (la liste ne le répète pas).
    class ChatbotsController < BaseController
      before_action { require_scope!(:projecto) }
      before_action :set_campfire
      before_action :set_chatbot, only: %i[update regenerate destroy]

      def index
        render json: { chatbots: @campfire.chatbots.order(:created_at).map { |bot| serialize(bot) } }
      end

      def create
        bot = @campfire.chatbots.create!(params.permit(:name, :service))
        render json: { chatbot: serialize(bot, with_token: true) }, status: :created
      end

      def update
        permitted = params.permit(:name, :active)
        permitted[:active] = ActiveModel::Type::Boolean.new.cast(permitted[:active]) if permitted.key?(:active)
        @chatbot.update!(permitted)
        render json: { chatbot: serialize(@chatbot.reload) }
      end

      def regenerate
        @chatbot.regenerate_token
        render json: { chatbot: serialize(@chatbot.reload, with_token: true) }
      end

      def destroy
        @chatbot.destroy!
        head :no_content
      end

      private

      def set_campfire
        return if performed?

        @campfire = visible_recordings.where(recordable_type: "Campfire").find(params[:recording_id]).recordable
      end

      def set_chatbot
        return if performed?

        @chatbot = @campfire.chatbots.find(params[:id])
      end

      def serialize(bot, with_token: false)
        json = { id: bot.id, name: bot.name, service: bot.service, active: bot.active, created_at: bot.created_at }
        json[:token] = bot.token if with_token
        json
      end
    end
  end
end
