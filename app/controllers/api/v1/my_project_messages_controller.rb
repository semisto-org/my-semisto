module Api
  module V1
    # v2 : l'onglet « Messages » d'un projet (`MessagesDuProjet`). L'app React
    # ne connaît que l'identifiant du projet : il se résout dans SON hub, qui
    # doit être l'un des miens, puis dans `Project.openable_by` de ce hub (la
    # porte de l'écran v1). Un projet d'un hub dont je ne suis pas membre, une
    # session Academy fermée, la corbeille ou un gabarit répondent 404, comme un
    # projet absent. `tableau` (facultatif) choisit l'un des tableaux visibles du
    # projet ; un autre identifiant répond 404.
    class MyProjectMessagesController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        dans_le_hub_du_projet do |projet, hub|
          vue = MessagesDuProjet.new(Current.user, projet, hub, tableau_id: params[:tableau])
          render json: { project_messages: vue.as_json }
        rescue MessagesDuProjet::TableauInconnu
          render_not_found
        end
      end

      # La page d'un message (`MessageDuProjet`), par la même porte que l'onglet :
      # un message hors des tableaux visibles du projet, ou à la corbeille, 404.
      def show
        dans_le_hub_du_projet do |projet, hub|
          vue = MessageDuProjet.new(Current.user, projet, hub, params[:id])
          noter_la_visite(vue.message)
          render json: { project_message: vue.as_json }
        end
      end

      private

      # Comme `messages#show` (`note_visit`) : ouvrir le message compte comme une
      # visite. Une trace de confort n'échoue jamais la lecture.
      def noter_la_visite(message)
        RecordingVisit.touch_visit(user: Current.user, recording: message)
      rescue StandardError
        nil
      end

      def dans_le_hub_du_projet
        projet = Project.find(params[:project_id])
        hub = Current.user.memberships.find_by(hub_id: projet.hub_id)&.hub
        raise ActiveRecord::RecordNotFound unless hub

        Current.set(hub: hub) do
          # Le scope se juge dans le hub du PROJET, pas seulement dans celui du jeton.
          next render_error("insufficient_scope", :forbidden, required: "projecto") unless @current_api_token.scope?(:projecto, hub)

          yield Project.openable_by(Current.user, hub).where(is_template: false).find(projet.id), hub
        end
      end
    end
  end
end
