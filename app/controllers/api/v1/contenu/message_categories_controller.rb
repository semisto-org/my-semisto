module Api
  module V1
    module Contenu
      # « Modifier les catégories… » par jeton (`MessageCategoriesController`) :
      # le référentiel de catégories d'un tableau de messages — le lister (amorcé
      # depuis la graine du hub, comme à l'ouverture de l'écran), en ajouter une
      # en fin, la renommer (miroir des messages suivi), la supprimer (messages
      # détachés). Tout membre du projet, comme chez eux.
      #
      # `MessageCategory` n'est pas un recordable : il n'hérite pas de la garde
      # d'écriture du modèle (#1170). L'écriture se demande donc ici.
      class MessageCategoriesController < BaseController
        before_action :load_board

        # « Nouvelles du mois » au QG : réservée aux admins du hub (règle #1807), comme sa pose sur un message.
        rescue_from MessageCategory::Reserved do
          render_error("category_reserved", :forbidden)
        end

        # GET /message_boards/{id}/categories
        def index
          MessageCategory.seed_defaults!(@board.bucket) if @board.bucket.writable_by?(Current.user)
          render json: { categories: scoped.ordered.map { |c| category_json(c) } }
        end

        # POST /message_boards/{id}/categories — `name` (requis), `emoji`.
        def create
          exiger_ecriture!(@board.bucket)
          category = MessageCategory.append(@board.bucket, category_params, by: Current.user)
          return render_invalid_category(category) unless category.persisted?

          render json: { category: category_json(category) }, status: :created
        end

        # PATCH /message_boards/{id}/categories/{category_id}
        def update
          exiger_ecriture!(@board.bucket)
          category = scoped.find(params[:category_id])
          return render_invalid_category(category) unless category.rename(category_params, by: Current.user)

          render json: { category: category_json(category) }
        end

        # DELETE /message_boards/{id}/categories/{category_id}
        def destroy
          exiger_ecriture!(@board.bucket)
          scoped.find(params[:category_id]).discard!(by: Current.user)
          head :no_content
        end

        private

        def load_board
          @board = recording_of!("MessageBoard", params[:message_board_id])
        end

        def scoped = MessageCategory.where(bucket: @board.bucket)

        def category_params
          params.permit(:name, :emoji).to_h.slice("name", "emoji")
        end

        def category_json(category)
          { id: category.id, name: category.name, emoji: category.emoji, position: category.position,
            label: category.label }
        end

        def render_invalid_category(category)
          render_error("validation_failed", :unprocessable_content, details: category.errors.full_messages)
        end
      end
    end
  end
end
