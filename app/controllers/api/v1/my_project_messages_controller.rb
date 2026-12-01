module Api
  module V1
    # v2 : l'onglet « Messages » d'un projet (`MessagesDuProjet`). L'app React
    # ne connaît que l'identifiant du projet : il se résout dans SON hub, qui
    # doit être l'un des miens, puis dans `Project.openable_by` de ce hub (la
    # porte de l'écran v1). Un projet d'un hub dont je ne suis pas membre, une
    # session Academy fermée, la corbeille ou un gabarit répondent 404, comme un
    # projet absent.
    class MyProjectMessagesController < BaseController
      before_action -> { require_scope!(:projecto) }

      def index
        projet = Project.find(params[:project_id])
        hub = Current.user.memberships.find_by(hub_id: projet.hub_id)&.hub
        raise ActiveRecord::RecordNotFound unless hub

        Current.set(hub: hub) do
          projet = Project.openable_by(Current.user, hub).where(is_template: false).find(projet.id)
          render json: { project_messages: MessagesDuProjet.new(Current.user, projet, hub).as_json }
        end
      end
    end
  end
end
