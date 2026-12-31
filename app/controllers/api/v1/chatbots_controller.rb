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
      # Un refus de validation nomme aussi ses champs (`fields`), pour que l'écran
      # marque et rende le focus au champ fautif plutôt qu'au bouton.
      rescue_from ActiveRecord::RecordInvalid do |e|
        render_error("invalid", :unprocessable_content, messages: e.record.errors.full_messages,
                     fields: e.record.errors.attribute_names.map(&:to_s))
      end

      # L'écran (`/app/chats/:id/chatbots`, jeton de session) reçoit aussi ce
      # qu'il affiche comme la v1 : le salon et son projet, et l'URL de webhook
      # de chaque bot (la v1 la montrait, copiable, à quiconque gère les bots du
      # salon). Un jeton Bearer garde la liste sans secret.
      def index
        screen = @current_api_token.is_a?(SessionApiToken)
        json = { chatbots: @campfire.chatbots.order(:created_at).map { |bot| serialize(bot, with_token: screen) } }
        json[:campfire] = campfire_json if screen
        render json: json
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

        @recording = visible_recordings.where(recordable_type: "Campfire").find(params[:recording_id])
        # Un salon à la corbeille, ou dont l'outil Chat est coupé dans le hub, n'a
        # plus de chatbots à gérer : 404, comme si le salon n'existait pas.
        raise ActiveRecord::RecordNotFound if @recording.status == "trashed"
        raise ActiveRecord::RecordNotFound if Tool.disabled_kinds_for(Current.hub).include?(@recording.tool_kind)
        @campfire = @recording.recordable
      end

      def campfire_json
        project = @recording.bucket
        { id: @recording.id, title: @recording.title, href: MessagingHub::Links.salon(@recording),
          project: { id: project.id, name: project.name, href: "/app/projects/#{project.id}" } }
      end

      def set_chatbot
        return if performed?

        @chatbot = @campfire.chatbots.find(params[:id])
      end

      def serialize(bot, with_token: false)
        json = { id: bot.id, name: bot.name, service: bot.service, active: bot.active, created_at: bot.created_at }
        if with_token
          json[:token] = bot.token
          json[:webhook_url] = chatbot_lines_url(bot.token)
        end
        json
      end
    end
  end
end
