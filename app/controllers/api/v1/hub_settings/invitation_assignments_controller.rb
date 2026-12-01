module Api
  module V1
    module HubSettings
      # #812 — « et maintenant, dans quels projets ? » : l'étape qui suit une
      # invitation, par l'API. `user_ids` sont BORNÉS AU HUB et `project_ids` aux
      # projets ACTIFS du hub (`HubInvitation.membres` / `.affecter!`, les mêmes
      # que l'écran) : un id forgé d'ailleurs ne désigne rien et ne s'écrit pas.
      class InvitationAssignmentsController < BaseController
        def create
          users = HubInvitation.membres(current_hub, params.require(:user_ids))
          return render_error("users_not_in_hub", :unprocessable_content) if users.empty?

          projects = HubInvitation.affecter!(hub: current_hub, users: users, project_ids: params.require(:project_ids))
          render json: { user_ids: users.map(&:id), project_ids: projects.map(&:id) }, status: :created
        end
      end
    end
  end
end
