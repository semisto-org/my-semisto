module Api
  module V1
    module HubSettings
      # 2026-10-23 — L'ÉQUIPE ÉDITORIALE des carnets par l'API, miroir de
      # `::HubSettings::NotebookTeamController` : `reviewer_ids` (les relecteurs)
      # et `designer_ids` (le graphiste), des membres du hub ; chaque liste
      # envoyée remplace l'équipe de ce rôle.
      class NotebookTeamController < BaseController
        def show = render(json: team_json)

        def update
          NotebookTeamMember.assign!(current_hub, "reviewer", params[:reviewer_ids]) if params.key?(:reviewer_ids)
          NotebookTeamMember.assign!(current_hub, "designer", params[:designer_ids]) if params.key?(:designer_ids)
          render json: team_json
        end

        private

        def team_json
          people = ->(role) { NotebookTeamMember.members_for(current_hub, role).map { { id: _1.id, name: _1.display_name } } }
          { notebook_team: { reviewers: people.("reviewer"), designers: people.("designer") } }
        end
      end
    end
  end
end
