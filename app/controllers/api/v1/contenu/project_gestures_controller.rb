module Api
  module V1
    module Contenu
      # Deux gestes de l'en-tête d'un projet (`NeedleUpdatesController`,
      # `NovaSharingsController`) : la santé du projet (l'aiguille) et le
      # partage gouverné vers le réseau Nova (ISC-33).
      class ProjectGesturesController < BaseController
        # ISC-33 — ouvrir un projet aux autres hubs est une décision de
        # gouvernance : réservé à un ADMIN du hub, comme `require_admin` à l'écran.
        before_action :require_api_admin!, only: %i[share_with_nova unshare_with_nova]
        before_action :set_project

        # POST /projects/{id}/needle_updates — `status` (on_track | some_risk |
        # concerned), `note`. Comme l'écran : un MEMBRE du projet seulement
        # (ISC-39/46) ; le projet est résolu dans le hub du jeton.
        def needle_update
          return render_error("not_a_member", :forbidden) unless @project.member_ids.include?(Current.user.id)

          needle = @project.needle_updates.create!(person: Current.user, status: params.require(:status),
                                                   note: params[:note])
          render json: { needle_update: { id: needle.id, project_id: @project.id, status: needle.status,
                                          note: needle.note, created_at: needle.created_at.iso8601 } },
                 status: :created
        end

        # POST|DELETE /projects/{id}/nova_sharing
        def share_with_nova
          NovaSharingRule.find_or_create_by!(project: @project) { |r| r.shared_by = Current.user }
          render json: { nova_shared: true, project_id: @project.id }, status: :created
        end

        def unshare_with_nova
          @project.nova_sharing_rule&.destroy
          render json: { nova_shared: false, project_id: @project.id }
        end

        private

        def set_project
          @project = current_hub.projects.find(params[:project_id])
        end
      end
    end
  end
end
